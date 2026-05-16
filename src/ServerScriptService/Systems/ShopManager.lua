-- ServerScriptService/Systems/ShopManager.lua
-- Handles shop purchases, global stock, and tool granting
-- Restocking logic will be added later

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)
local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
local PurchaseManager = require(ServerScriptService.Systems.PurchaseManager)
local ShopManager = {}

-- Global stock (prepared for restocking system later)
-- For now, items have high stock that won't run out
local DEFAULT_STOCK = 999

local globalStock = {
	bots = {},
	cubes = {},
}

-- Purchase result codes
local PurchaseResult = {
	SUCCESS = "success",
	INSUFFICIENT_FUNDS = "insufficient_funds",
	OUT_OF_STOCK = "out_of_stock",
	INVALID_ITEM = "invalid_item",
	PROFILE_NOT_LOADED = "profile_not_loaded",
	ERROR = "error",
}

-- Initialize global stock with default values
local function initializeStock()
	-- Initialize bot stock
	for _, bot in ipairs(BotData.Bots) do
		globalStock.bots[bot.id] = DEFAULT_STOCK
	end
	
	-- Initialize cube stock
	for _, cube in ipairs(CubeData.Cubes) do
		globalStock.cubes[cube.id] = DEFAULT_STOCK
	end
	
	print("[ShopManager] Initialized stock for", #BotData.Bots, "bots and", #CubeData.Cubes, "cubes")
end

-- Get item data by type and id
local function getItemData(itemType, itemId)
	if itemType == "bot" then
		return BotData.GetById(itemId)
	elseif itemType == "cube" then
		return CubeData.GetById(itemId)
	end
	return nil
end

-- Get stock for an item
local function getStock(itemType, itemId)
	if itemType == "bot" then
		return globalStock.bots[itemId] or 0
	elseif itemType == "cube" then
		return globalStock.cubes[itemId] or 0
	end
	return 0
end

-- Decrement stock for an item
local function decrementStock(itemType, itemId)
	if itemType == "bot" and globalStock.bots[itemId] then
		globalStock.bots[itemId] = globalStock.bots[itemId] - 1
		return globalStock.bots[itemId]
	elseif itemType == "cube" and globalStock.cubes[itemId] then
		globalStock.cubes[itemId] = globalStock.cubes[itemId] - 1
		return globalStock.cubes[itemId]
	end
	return 0
end

-- Grant tool to player (uses InventoryComponent:CreateTool for consistency)
local function grantTool(player, itemType, itemId, uuid, inventoryComponent)
	local backpack = player:FindFirstChild("Backpack")
	if not backpack then
		warn("[ShopManager] Backpack not found for", player.Name)
		return false
	end
	
	-- Use InventoryComponent:CreateTool to create the tool with visual mesh
	local newTool = inventoryComponent:CreateTool(itemType, itemId, uuid)
	if not newTool then
		warn("[ShopManager] Failed to create tool for", itemType, itemId)
		return false
	end
	
	-- Parent to backpack
	newTool.Parent = backpack
	
	print("[ShopManager] Granted", newTool.Name, "to", player.Name)
	return true
end

-- Process purchase request
local function processPurchase(player, purchaseData)
	local itemType = purchaseData.itemType
	local itemId = purchaseData.itemId
	
	-- Validate input
	if not itemType or not itemId then
		return {
			success = false,
			result = PurchaseResult.INVALID_ITEM,
			message = "Invalid purchase request"
		}
	end
	
	-- Get item data
	local itemData = getItemData(itemType, itemId)
	if not itemData then
		return {
			success = false,
			result = PurchaseResult.INVALID_ITEM,
			message = "Item not found"
		}
	end
	
	-- Get player's profile
	local playerServer = PlayerServerManager.GetPlayerServer(player)
	if not playerServer then
		return {
			success = false,
			result = PurchaseResult.PROFILE_NOT_LOADED,
			message = "Player data not loaded"
		}
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		return {
			success = false,
			result = PurchaseResult.PROFILE_NOT_LOADED,
			message = "Profile not loaded"
		}
	end
	
	local profileData = profileComponent:GetProfileDataRef()
	if not profileData then
		return {
			success = false,
			result = PurchaseResult.PROFILE_NOT_LOADED,
			message = "Profile data not available"
		}
	end
	
	-- Check stock
	local currentStock = getStock(itemType, itemId)
	if currentStock <= 0 then
		return {
			success = false,
			result = PurchaseResult.OUT_OF_STOCK,
			message = itemData.displayName .. " is out of stock!"
		}
	end
	
	-- Check if player has enough money
	local price = itemData.price
	if profileData.money < price then
		return {
			success = false,
			result = PurchaseResult.INSUFFICIENT_FUNDS,
			message = "Not enough money!"
		}
	end
	
	-- Deduct money
	profileData.money = profileData.money - price
	
	-- Decrement stock
	local newStock = decrementStock(itemType, itemId)
	
	-- Save to inventory and get UUID
	local inventoryComponent = playerServer:GetComponent("Inventory")
	if not inventoryComponent then
		-- Refund if inventory component not found
		profileData.money = profileData.money + price
		return {
			success = false,
			result = PurchaseResult.ERROR,
			message = "Inventory system unavailable"
		}
	end
	
	local uuid = inventoryComponent:AddItem(itemType, itemId)
	if not uuid then
		-- Refund if save failed
		profileData.money = profileData.money + price
		return {
			success = false,
			result = PurchaseResult.ERROR,
			message = "Failed to save item"
		}
	end
	
	-- Grant tool to player
	local toolGranted = grantTool(player, itemType, itemId, uuid, inventoryComponent)
	if not toolGranted then
		-- Remove from inventory and refund if tool grant failed
		inventoryComponent:RemoveItem(itemType, uuid)
		profileData.money = profileData.money + price
		return {
			success = false,
			result = PurchaseResult.ERROR,
			message = "Failed to grant item"
		}
	end
	
	-- Send money update to client
	RemoteService:FireClient(player, RemoteDefinitions.Events.MONEY_UPDATE, profileData.money)
	
	-- Broadcast stock update to all clients (for UI updates)
	RemoteService:FireAllClients(RemoteDefinitions.Events.STOCK_UPDATE, {
		itemType = itemType,
		itemId = itemId,
		newStock = newStock,
	})
	
	return {
		success = true,
		result = PurchaseResult.SUCCESS,
		message = "Purchased " .. itemData.displayName .. "!",
		itemType = itemType,
		itemId = itemId,
		newMoney = profileData.money,
		newStock = newStock,
	}
end

-- Handle purchase request from client
local function onPurchaseRequest(player, purchaseData)
	print("[ShopManager] Purchase request from", player.Name, ":", purchaseData.itemType, purchaseData.itemId)
	
	-- Process the purchase
	local result = processPurchase(player, purchaseData)
	
	-- Send result back to client
	RemoteService:FireClient(player, RemoteDefinitions.Events.PURCHASE_RESULT, result)
	
	if result.success then
		print("[ShopManager] Purchase successful for", player.Name)
	else
		print("[ShopManager] Purchase failed for", player.Name, ":", result.message)
	end
end

-- Handle Robux purchase request from client
local function onRobuxPurchaseRequest(player, purchaseData)
	local itemType = purchaseData.itemType
	local itemId = purchaseData.itemId
	
	print("[ShopManager] Robux purchase request from", player.Name, ":", itemType, itemId)
	
	-- Validate and prompt via PurchaseManager
	if itemType == "cube" then
		PurchaseManager.PromptCube(player, itemId)
	elseif itemType == "bot" then
		PurchaseManager.PromptBot(player, itemId)
	else
		warn("[ShopManager] Invalid item type for Robux purchase:", itemType)
	end
end

-- Get current stock (for external queries)
function ShopManager.GetStock(itemType, itemId)
	return getStock(itemType, itemId)
end

-- Get all stock (for syncing to clients)
function ShopManager.GetAllStock()
	return {
		bots = globalStock.bots,
		cubes = globalStock.cubes,
	}
end

-- Initialize the manager
function ShopManager.Initialize()
	-- Initialize stock
	initializeStock()
	
	-- Listen for purchase requests (money)
	RemoteService:Connect(RemoteDefinitions.Events.PURCHASE_ITEM, onPurchaseRequest)
	
	-- Listen for Robux purchase requests
	RemoteService:Connect(RemoteDefinitions.Events.PURCHASE_ROBUX, onRobuxPurchaseRequest)
	
	print("[ShopManager] Initialized")
end

-- Auto-initialize
ShopManager.Initialize()

return ShopManager
