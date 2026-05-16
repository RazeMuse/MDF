-- ServerScriptService/Systems/PurchaseManager.lua
-- Handles all Robux purchases (Developer Products and Game Passes)
-- Singleton pattern - initialized once at game start

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local CubeData = require(ReplicatedStorage.Shared.CubeData)
local BotData = require(ReplicatedStorage.Shared.BotData)
local Constants = require(ReplicatedStorage.Shared.Constants)

local PurchaseManager = {}

-- Track initialization
local initialized = false

-- === GAMEPASS CACHE ===
-- Stores ownership per player: { [userId] = { [passId] = true/false } }
local playerGamePassCache = {}

-- === PRODUCT LOOKUP ===
-- Built at initialization: { [productId] = { itemType = "cube"/"bot", itemId = "BitCube", itemData = {...} } }
local productIdLookup = {}

-- === DEVELOPER PRODUCT DEFINITIONS ===
-- For non-item products (money packs, boosts, etc.)
-- Handler receives (player, profile) and should return true if successful
local DeveloperProducts = {
	-- Example: Money pack
	-- [123456789] = {
	-- 	name = "1000 Cash",
	-- 	handler = function(player, profile)
	-- 		profile.money = (profile.money or 0) + 1000
	-- 		RemoteService:FireClient(player, RemoteDefinitions.Events.MONEY_UPDATE, profile.money)
	-- 		return true
	-- 	end
	-- },
}

-- === GAME PASS DEFINITIONS ===
-- Add your game passes here
-- Handler is called when ownership is first confirmed (on join or mid-session purchase)
local GamePasses = {
	-- Auto-Collect gamepass
	[Constants.Gamepasses.AUTOCOLLECT.id] = {
		name = Constants.Gamepasses.AUTOCOLLECT.name,
		handler = function(player, profile)
			-- Fire event so AutocollectComponent can respond
			GameEvents.AutocollectEnabled:Fire(player)
			print("[PurchaseManager] Autocollect enabled for", player.Name)
		end
	},
}

-- === HELPER FUNCTIONS ===

-- Get player's profile from PlayerServer
local function getPlayerProfile(player)
	local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	local playerServer = PlayerServerManager.GetPlayerServer(player)
	
	if not playerServer then
		warn("[PurchaseManager] No PlayerServer found for:", player.Name)
		return nil
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent then
		warn("[PurchaseManager] No ProfileComponent found for:", player.Name)
		return nil
	end
	
	return profileComponent:GetProfileDataRef()
end

-- Get player's InventoryComponent
local function getInventoryComponent(player)
	local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	local playerServer = PlayerServerManager.GetPlayerServer(player)
	
	if not playerServer then
		warn("[PurchaseManager] No PlayerServer found for:", player.Name)
		return nil
	end
	
	return playerServer:GetComponent("Inventory")
end

-- Build the product lookup table from CubeData and BotData
local function buildProductLookup()
	productIdLookup = {}
	
	-- Add cubes
	for _, cube in ipairs(CubeData.Cubes) do
		if cube.devProductId then
			productIdLookup[cube.devProductId] = {
				itemType = "cube",
				itemId = cube.id,
				itemData = cube,
			}
		end
	end
	
	-- Add bots
	for _, bot in ipairs(BotData.Bots) do
		if bot.devProductId then
			productIdLookup[bot.devProductId] = {
				itemType = "bot",
				itemId = bot.id,
				itemData = bot,
			}
		end
	end
	
	print("[PurchaseManager] Built product lookup with", #CubeData.Cubes, "cubes and", #BotData.Bots, "bots")
end

-- === DEVELOPER PRODUCT HANDLING ===

-- Process receipt callback (called by Roblox when purchase completes)
local function processReceipt(receiptInfo)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		-- Player left before purchase processed, will retry next session
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	
	local productId = receiptInfo.ProductId
	
	-- Check if it's a cube/bot product
	local itemInfo = productIdLookup[productId]
	if itemInfo then
		-- Get inventory component
		local inventoryComponent = getInventoryComponent(player)
		if not inventoryComponent then
			-- Profile/inventory not loaded yet, will retry
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		
		-- Add item to inventory
		local ok, result = pcall(function()
			local uuid = inventoryComponent:AddItem(itemInfo.itemType, itemInfo.itemId)
			if not uuid then
				return false
			end
			
			-- Create tool and give to player immediately
			local tool = inventoryComponent:CreateTool(itemInfo.itemType, itemInfo.itemId, uuid)
			if tool then
				local backpack = player:FindFirstChild("Backpack")
				if backpack then
					tool.Parent = backpack
				end
			end
			
			return true
		end)
		
		if not ok then
			warn("[PurchaseManager] Error processing item purchase for", player.Name, ":", result)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		
		if result then
			print("[PurchaseManager]", player.Name, "purchased:", itemInfo.itemData.displayName)
			
			-- Track Robux spent for leaderboards
			local profile = getPlayerProfile(player)
			if profile and profile.stats and receiptInfo.CurrencySpent and receiptInfo.CurrencySpent > 0 then
				profile.stats.totalRobuxSpent = (profile.stats.totalRobuxSpent or 0) + receiptInfo.CurrencySpent
				
				-- Trigger immediate leaderboard update
				local LeaderboardManager = require(ServerScriptService.Systems.LeaderboardManager)
				LeaderboardManager.OnRobuxSpent(player, profile)
			end
			
			-- Notify client of successful Robux purchase
			RemoteService:FireClient(player, RemoteDefinitions.Events.PURCHASE_RESULT, {
				success = true,
				message = "Purchased " .. itemInfo.itemData.displayName .. "!",
			})
			
			return Enum.ProductPurchaseDecision.PurchaseGranted
		else
			warn("[PurchaseManager] Failed to add item for", player.Name)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end
	
	-- Check if it's a custom product (money packs, etc.)
	local productInfo = DeveloperProducts[productId]
	if productInfo then
		-- Get player profile
		local profile = getPlayerProfile(player)
		if not profile then
			-- Profile not loaded yet, will retry
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		
		-- Call the product handler with pcall for safety
		local success = false
		local ok, err = pcall(function()
			success = productInfo.handler(player, profile)
		end)
		
		if not ok then
			warn("[PurchaseManager] Error processing product", productInfo.name, "for", player.Name, ":", err)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		
		if success then
			print("[PurchaseManager]", player.Name, "purchased:", productInfo.name)
			
			-- Track Robux spent for leaderboards
			if profile.stats and receiptInfo.CurrencySpent and receiptInfo.CurrencySpent > 0 then
				profile.stats.totalRobuxSpent = (profile.stats.totalRobuxSpent or 0) + receiptInfo.CurrencySpent
				
				-- Trigger immediate leaderboard update
				local LeaderboardManager = require(ServerScriptService.Systems.LeaderboardManager)
				LeaderboardManager.OnRobuxSpent(player, profile)
			end
			
			return Enum.ProductPurchaseDecision.PurchaseGranted
		else
			warn("[PurchaseManager] Handler returned false for", productInfo.name)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end
	
	-- Unknown product
	warn("[PurchaseManager] Unknown product ID:", productId)
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- === GAME PASS HANDLING ===

-- Check all defined gamepasses for a player and cache results
local function checkGamePassesForPlayer(player, profile)
	local userId = player.UserId
	playerGamePassCache[userId] = {}
	
	for passId, passInfo in pairs(GamePasses) do
		-- Use pcall to handle potential API errors
		local success, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
		end)
		
		if success then
			playerGamePassCache[userId][passId] = owns
			
			if owns then
				print("[PurchaseManager]", player.Name, "owns gamepass:", passInfo.name)
				-- Call handler to apply benefits
				local handlerOk, handlerErr = pcall(function()
					passInfo.handler(player, profile)
				end)
				
				if not handlerOk then
					warn("[PurchaseManager] Error in gamepass handler for", passInfo.name, ":", handlerErr)
				end
			end
		else
			warn("[PurchaseManager] Failed to check gamepass", passId, "for", player.Name, ":", owns)
			playerGamePassCache[userId][passId] = false
		end
	end
end

-- Handle mid-session gamepass purchases
local function onGamePassPurchaseFinished(player, gamePassId, wasPurchased)
	if not wasPurchased then
		return
	end
	
	local userId = player.UserId
	
	-- Get profile for tracking
	local profile = getPlayerProfile(player)
	
	-- Track Robux spent for leaderboards (for ANY gamepass)
	if profile and profile.stats then
		-- Check if already counted (prevent double-counting)
		if not profile.stats.countedGamePasses[gamePassId] then
			-- Fetch the base price from server (secure)
			local infoSuccess, info = pcall(function()
				return MarketplaceService:GetProductInfo(gamePassId, Enum.InfoType.GamePass)
			end)
			
			if infoSuccess and info and info.PriceInRobux and info.PriceInRobux > 0 then
				profile.stats.totalRobuxSpent = (profile.stats.totalRobuxSpent or 0) + info.PriceInRobux
				profile.stats.countedGamePasses[gamePassId] = true
				
				-- Trigger immediate leaderboard update
				local LeaderboardManager = require(ServerScriptService.Systems.LeaderboardManager)
				LeaderboardManager.OnRobuxSpent(player, profile)
				
				print("[PurchaseManager] Tracked gamepass purchase:", gamePassId, "price:", info.PriceInRobux)
			end
		end
	end
	
	-- Handle gamepass benefits (only for defined gamepasses)
	local passInfo = GamePasses[gamePassId]
	if not passInfo then
		return
	end
	
	-- Update cache
	if not playerGamePassCache[userId] then
		playerGamePassCache[userId] = {}
	end
	playerGamePassCache[userId][gamePassId] = true
	
	if not profile then
		warn("[PurchaseManager] Could not apply gamepass benefits - no profile:", player.Name)
		return
	end
	
	local ok, err = pcall(function()
		passInfo.handler(player, profile)
	end)
	
	if ok then
		print("[PurchaseManager]", player.Name, "purchased gamepass:", passInfo.name)
	else
		warn("[PurchaseManager] Error applying gamepass benefits:", err)
	end
end

-- Clean up when player leaves
local function onPlayerRemoving(player)
	local userId = player.UserId
	playerGamePassCache[userId] = nil
end

-- === PUBLIC API ===

-- Check if player owns a gamepass (uses cache for fast lookup)
function PurchaseManager.PlayerOwnsGamePass(player, gamePassId)
	local userId = player.UserId
	local cache = playerGamePassCache[userId]
	
	if cache and cache[gamePassId] ~= nil then
		return cache[gamePassId]
	end
	
	-- Cache miss - shouldn't happen if CheckGamePassesForPlayer was called
	-- Fall back to API call (will be cached by Roblox)
	local success, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(userId, gamePassId)
	end)
	
	if success then
		-- Update our cache
		if not playerGamePassCache[userId] then
			playerGamePassCache[userId] = {}
		end
		playerGamePassCache[userId][gamePassId] = owns
		return owns
	end
	
	warn("[PurchaseManager] Failed to check gamepass ownership")
	return false
end

-- Prompt player to purchase a developer product
function PurchaseManager.PromptProduct(player, productId)
	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, productId)
	end)
	
	if not ok then
		warn("[PurchaseManager] Failed to prompt product purchase:", err)
	end
end

-- Prompt player to purchase a cube by item ID
function PurchaseManager.PromptCube(player, cubeId)
	local cubeData = CubeData.GetById(cubeId)
	if not cubeData or not cubeData.devProductId then
		warn("[PurchaseManager] Invalid cube or no devProductId:", cubeId)
		return
	end
	
	PurchaseManager.PromptProduct(player, cubeData.devProductId)
end

-- Prompt player to purchase a bot by item ID
function PurchaseManager.PromptBot(player, botId)
	local botData = BotData.GetById(botId)
	if not botData or not botData.devProductId then
		warn("[PurchaseManager] Invalid bot or no devProductId:", botId)
		return
	end
	
	PurchaseManager.PromptProduct(player, botData.devProductId)
end

-- Prompt player to purchase a game pass
function PurchaseManager.PromptGamePass(player, gamePassId)
	-- Check if already owned
	if PurchaseManager.PlayerOwnsGamePass(player, gamePassId) then
		warn("[PurchaseManager] Player already owns gamepass:", gamePassId)
		return
	end
	
	local ok, err = pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, gamePassId)
	end)
	
	if not ok then
		warn("[PurchaseManager] Failed to prompt gamepass purchase:", err)
	end
end

-- Get product info (for UI display)
function PurchaseManager.GetProductInfo(productId)
	-- Check item products first
	local itemInfo = productIdLookup[productId]
	if itemInfo then
		return {
			name = itemInfo.itemData.displayName,
			itemType = itemInfo.itemType,
			itemId = itemInfo.itemId,
		}
	end
	
	-- Check custom products
	return DeveloperProducts[productId]
end

-- Get gamepass info (for UI display)
function PurchaseManager.GetGamePassInfo(gamePassId)
	return GamePasses[gamePassId]
end

-- Get all defined gamepass IDs
function PurchaseManager.GetAllGamePassIds()
	local ids = {}
	for passId, _ in pairs(GamePasses) do
		table.insert(ids, passId)
	end
	return ids
end

-- Get all defined product IDs
function PurchaseManager.GetAllProductIds()
	local ids = {}
	
	-- Add item product IDs
	for productId, _ in pairs(productIdLookup) do
		table.insert(ids, productId)
	end
	
	-- Add custom product IDs
	for productId, _ in pairs(DeveloperProducts) do
		table.insert(ids, productId)
	end
	
	return ids
end

-- === INITIALIZATION ===

function PurchaseManager.Initialize()
	if initialized then
		warn("[PurchaseManager] Already initialized!")
		return
	end
	
	-- Build product lookup from CubeData and BotData
	buildProductLookup()
	
	-- Set up receipt processing for developer products
	MarketplaceService.ProcessReceipt = processReceipt
	
	-- Set up gamepass purchase listener for mid-session purchases
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onGamePassPurchaseFinished)
	
	-- Listen for profile loaded to check gamepasses
	GameEvents.ProfileLoaded.Event:Connect(function(player)
		local profile = getPlayerProfile(player)
		if profile then
			checkGamePassesForPlayer(player, profile)
		end
	end)
	
	-- Clean up cache when player leaves
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	
	initialized = true
	print("[PurchaseManager] Initialized")
	print("[PurchaseManager] Initialized")
end

-- Auto-initialize when required
PurchaseManager.Initialize()

return PurchaseManager
