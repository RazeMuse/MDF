-- ReplicatedStorage/Modules/LocalComponents/ShopComponent.lua
-- Handles shop UI interactions: proximity prompts, opening/closing frames, animations, purchases

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local MarketplaceService = game:GetService("MarketplaceService")

-- Data modules
local CubeData = require(ReplicatedStorage.Shared.CubeData)
local BotData = require(ReplicatedStorage.Shared.BotData)
local MoneyFormatter = require(ReplicatedStorage.Shared.MoneyFormatter)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

-- UI Templates
local CubeDataFrame = ReplicatedStorage:WaitForChild("UI"):WaitForChild("CubeDataFrame")
local BotDataFrame = ReplicatedStorage:WaitForChild("UI"):WaitForChild("BotDataFrame")

local ShopComponent = {}
ShopComponent.__index = ShopComponent

-- Configuration
local TWEEN_INFO = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TWEEN_INFO_CLOSE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local TOPBAR_HIDDEN_POSITION = UDim2.new(0.5, 0, -0.2, 0) -- Off-screen above
local TOPBAR_VISIBLE_POSITION = UDim2.new(0.5, 0, 0, 0)  -- Original position
local HOTBAR_HIDDEN_POSITION = UDim2.new(0.5, 0, 1.2, 0) -- Off-screen below
local HOTBAR_VISIBLE_POSITION = UDim2.new(0.5, 0, 0.99, -5) -- Original position

-- Shop type to frame name mapping
local SHOP_FRAMES = {
	Bots = "BotsFrame",
	Cubes = "CubesFrame",
	Gears = "GearsFrame",
}

function ShopComponent.new(playerClient)
	local self = setmetatable({}, ShopComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- State
	self.currentShop = nil -- Currently open shop type (nil if none)
	self.isAnimating = false
	self.isPurchasing = false -- Prevent double-click purchases

	-- UI references
	self.topBar = nil
	self.hotBar = nil
	self.blur = nil
	self.shopFrames = {}
	self.closeButtons = {}
	self.originalSizes = {} -- Store original sizes for animation
	self.shopItemFrames = {} -- Track item frames for stock updates: { [itemType] = { [itemId] = frame } }

	-- Workspace references
	self.shopPrompts = {}

	self:Initialize()
	return self
end

function ShopComponent:Initialize()
	-- Get Blur effect from Lighting
	self.blur = Lighting:FindFirstChild("Blur")
	if self.blur then
		self.blur.Enabled = false -- Ensure it starts disabled
	else
		warn("[ShopComponent] Blur effect not found in Lighting")
	end

	-- Initialize item frame tracking
	self.shopItemFrames.bot = {}
	self.shopItemFrames.cube = {}

	-- Cache UI references
	local playerGui = self.player:WaitForChild("PlayerGui")
	local mainGUI = playerGui:WaitForChild("MainGUI", 10)
	local shopGUI = playerGui:WaitForChild("ShopGUI", 10)

	if mainGUI then
		self.topBar = mainGUI:WaitForChild("TopBar", 5)
	else
		warn("[ShopComponent] MainGUI not found")
	end

	-- Cache hotBar from Custom Inventory
	local customInventoryGUI = playerGui:WaitForChild("Custom Inventory", 10)
	if customInventoryGUI then
		self.hotBar = customInventoryGUI:WaitForChild("hotBar", 5)
	else
		warn("[ShopComponent] Custom Inventory GUI not found")
	end

	if shopGUI then
		-- Cache shop frames and connect close buttons
		for shopType, frameName in pairs(SHOP_FRAMES) do
			local frame = shopGUI:FindFirstChild(frameName)
			if frame then
				self.shopFrames[shopType] = frame
				self.originalSizes[shopType] = frame.Size -- Store original size
				frame.Visible = false -- Ensure hidden on start

				-- Find and connect close button
				local headingFrame = frame:FindFirstChild("HeadingFrame")
				if headingFrame then
					local closeButton = headingFrame:FindFirstChild("CloseButton")
					if closeButton then
						self.closeButtons[shopType] = closeButton
						local conn = closeButton.Activated:Connect(function()
							self:CloseShop()
						end)
						table.insert(self.connections, conn)
					end
				end
			else
				warn("[ShopComponent] Frame not found:", frameName)
			end
		end
	else
		warn("[ShopComponent] ShopGUI not found")
	end

	-- Connect to shop proximity prompts
	local shopsFolder = Workspace:WaitForChild("Shops")
	if shopsFolder then
		self:ConnectShopPrompt(shopsFolder, "BotsStall", "Bots")
		self:ConnectShopPrompt(shopsFolder, "CubesStall", "Cubes")
		self:ConnectShopPrompt(shopsFolder, "GearsStall", "Gears")
	else
		warn("[ShopComponent] Shops folder not found in Workspace")
	end

	-- Populate shop items
	self:PopulateCubesShop()
	self:PopulateBotsShop()

	-- Connect purchase event listeners
	self:ConnectPurchaseEvents()

	print("[ShopComponent] Initialized")
end

-- Connect to server purchase events
function ShopComponent:ConnectPurchaseEvents()
	-- Listen for purchase results
	local resultConn = RemoteService:Connect(RemoteDefinitions.Events.PURCHASE_RESULT, function(result)
		self:OnPurchaseResult(result)
	end)
	table.insert(self.connections, resultConn)

	-- Listen for stock updates (for global stock sync)
	local stockConn = RemoteService:Connect(RemoteDefinitions.Events.STOCK_UPDATE, function(stockData)
		self:OnStockUpdate(stockData)
	end)
	table.insert(self.connections, stockConn)
end

-- Request a purchase from the server
function ShopComponent:RequestPurchase(itemType, itemId)
	-- Prevent double-click
	if self.isPurchasing then
		return
	end

	self.isPurchasing = true

	-- Fire purchase request to server
	RemoteService:FireServer(RemoteDefinitions.Events.PURCHASE_ITEM, {
		itemType = itemType,
		itemId = itemId,
	})

	print("[ShopComponent] Requested purchase:", itemType, itemId)

	-- Reset purchasing state after a short delay (in case server doesn't respond)
	task.delay(5, function()
		self.isPurchasing = false
	end)
end

-- Request a Robux purchase from the server
function ShopComponent:RequestRobuxPurchase(itemType, itemId)
	-- Fire Robux purchase request to server (server will prompt MarketplaceService)
	RemoteService:FireServer(RemoteDefinitions.Events.PURCHASE_ROBUX, {
		itemType = itemType,
		itemId = itemId,
	})
	
	print("[ShopComponent] Requested Robux purchase:", itemType, itemId)
end
-- Handle purchase result from server
function ShopComponent:OnPurchaseResult(result)
	self.isPurchasing = false

	if result.success then
		print("[ShopComponent] Purchase successful:", result.message)
		-- TODO: Trigger notification component for success
		-- TODO: Trigger money animation in MoneyComponent
	else
		print("[ShopComponent] Purchase failed:", result.message)
		-- TODO: Trigger notification component for failure
	end

	-- Get notification component and show message (stub call)
	local notificationComponent = self.playerClient:GetComponent("Notification")
	if notificationComponent then
		notificationComponent:ShowNotification(result.message, result.success)
	end

	-- Get money component and trigger animation (stub call)
	if result.success then
		local moneyComponent = self.playerClient:GetComponent("Money")
		if moneyComponent then
			moneyComponent:PlayCostAnimation()
		end
	end
end

-- Handle stock updates from server
function ShopComponent:OnStockUpdate(stockData)
	local itemType = stockData.itemType
	local itemId = stockData.itemId
	local newStock = stockData.newStock

	-- Update the stock display for this item
	self:UpdateStockDisplay(itemType, itemId, newStock)
end

-- Update stock display for a specific item
function ShopComponent:UpdateStockDisplay(itemType, itemId, stock)
	local itemFrames = self.shopItemFrames[itemType]
	if not itemFrames then
		return
	end

	local frame = itemFrames[itemId]
	if not frame then
		return
	end

	local itemStock = frame:FindFirstChild("ItemStock")
	if itemStock then
		itemStock.Text = "x" .. tostring(stock) .. " Stock"
	end
end

function ShopComponent:PopulateCubesShop()
	local cubesFrame = self.shopFrames["Cubes"]
	if not cubesFrame then
		warn("[ShopComponent] CubesFrame not found")
		return
	end

	local scrollingFrame = cubesFrame:FindFirstChild("ScrollingFrame")
	if not scrollingFrame then
		warn("[ShopComponent] ScrollingFrame not found in CubesFrame")
		return
	end

	-- Clear existing items (except layout/padding)
	for _, child in ipairs(scrollingFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	-- Populate with cubes from CubeData
	local cubes = CubeData.GetAllSorted()
	for _, cubeInfo in ipairs(cubes) do
		local item = CubeDataFrame:Clone()
		item.Name = cubeInfo.id

		-- Track this frame for stock updates
		self.shopItemFrames.cube[cubeInfo.id] = item

		-- Set image
		local imageLabel = item:FindFirstChild("ImageLabel")
		if imageLabel then
			imageLabel.Image = cubeInfo.imageId
		end

		-- Set name
		local itemName = item:FindFirstChild("ItemName")
		if itemName then
			itemName.Text = cubeInfo.displayName
		end

		-- Set capacity (using ItemPower field)
		local itemPower = item:FindFirstChild("ItemPower")
		if itemPower then
			-- Number in light blue (169, 178, 255 = #A9B2FF), "capacity" in white
			local capacityNum = MoneyFormatter.FormatNoPrefix(cubeInfo.capacity)
			itemPower.Text = '<font color="#A9B2FF">' .. capacityNum .. '</font> <font color="#FFFFFF">cap.</font>'
		end

		-- Set stock (will be updated by server)
		local itemStock = item:FindFirstChild("ItemStock")
		if itemStock then
			itemStock.Text = "In Stock"
		end

		-- Set money price and connect buy button
		local moneyBuyButton = item:FindFirstChild("MoneyBuyButton")
		if moneyBuyButton then
			local priceLabel = moneyBuyButton:FindFirstChild("TextLabel")
			if priceLabel then
				priceLabel.Text = MoneyFormatter.Format(cubeInfo.price)
			end

			-- Connect buy button
			local buyConn = moneyBuyButton.Activated:Connect(function()
				self:RequestPurchase("cube", cubeInfo.id)
			end)
			table.insert(self.connections, buyConn)
		end

		-- Set robux price and connect buy button
		local robuxBuyButton = item:FindFirstChild("RobuxBuyButton")
		if robuxBuyButton and cubeInfo.devProductId then
			local robuxLabel = robuxBuyButton:FindFirstChild("TextLabel")
			
			-- Fetch price asynchronously
			task.spawn(function()
				local success, productInfo = pcall(function()
					return MarketplaceService:GetProductInfo(cubeInfo.devProductId, Enum.InfoType.Product)
				end)
				
				if success and productInfo and robuxLabel then
					robuxLabel.Text = '<font color="#01B757">R$</font>' .. tostring(productInfo.PriceInRobux or "?")
				elseif robuxLabel then
					robuxLabel.Text = '<font color="#01B757">R$</font>?'
				end
			end)
			
			-- Connect buy button
			local robuxConn = robuxBuyButton.Activated:Connect(function()
				self:RequestRobuxPurchase("cube", cubeInfo.id)
			end)
			table.insert(self.connections, robuxConn)
		elseif robuxBuyButton then
			-- No devProductId, hide or disable button
			robuxBuyButton.Visible = false
		end

		item.Visible = true
		item.Parent = scrollingFrame
	end

	print("[ShopComponent] Populated Cubes shop with", #cubes, "items")
end

function ShopComponent:PopulateBotsShop()
	local botsFrame = self.shopFrames["Bots"]
	if not botsFrame then
		warn("[ShopComponent] BotsFrame not found")
		return
	end

	local scrollingFrame = botsFrame:FindFirstChild("ScrollingFrame")
	if not scrollingFrame then
		warn("[ShopComponent] ScrollingFrame not found in BotsFrame")
		return
	end

	-- Clear existing items (except layout/padding)
	for _, child in ipairs(scrollingFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	-- Populate with bots from BotData
	local bots = BotData.GetAllSorted()
	for _, botInfo in ipairs(bots) do
		local item = BotDataFrame:Clone()
		item.Name = botInfo.id

		-- Track this frame for stock updates
		self.shopItemFrames.bot[botInfo.id] = item

		-- Set image
		local imageLabel = item:FindFirstChild("ImageLabel")
		if imageLabel then
			imageLabel.Image = botInfo.imageId
		end

		-- Set name
		local itemName = item:FindFirstChild("ItemName")
		if itemName then
			itemName.Text = botInfo.displayName
		end

		-- Set collect rate (using ItemPower field)
		local itemPower = item:FindFirstChild("ItemPower")
		if itemPower then
			-- Number in green (#56F851), "/s" in white
			local rateNum = MoneyFormatter.FormatNoPrefix(botInfo.collectRate)
			itemPower.Text = '<font color="#56F851">' .. rateNum .. '</font><font color="#FFFFFF">/s</font>'
		end

		-- Set stock (will be updated by server)
		local itemStock = item:FindFirstChild("ItemStock")
		if itemStock then
			itemStock.Text = "In Stock"
		end

		-- Set money price and connect buy button
		local moneyBuyButton = item:FindFirstChild("MoneyBuyButton")
		if moneyBuyButton then
			local priceLabel = moneyBuyButton:FindFirstChild("TextLabel")
			if priceLabel then
				priceLabel.Text = MoneyFormatter.Format(botInfo.price)
			end

			-- Connect buy button
			local buyConn = moneyBuyButton.Activated:Connect(function()
				self:RequestPurchase("bot", botInfo.id)
			end)
			table.insert(self.connections, buyConn)
		end

		-- Set robux price and connect buy button
		local robuxBuyButton = item:FindFirstChild("RobuxBuyButton")
		if robuxBuyButton and botInfo.devProductId then
			local robuxLabel = robuxBuyButton:FindFirstChild("TextLabel")
			
			-- Fetch price asynchronously
			task.spawn(function()
				local success, productInfo = pcall(function()
					return MarketplaceService:GetProductInfo(botInfo.devProductId, Enum.InfoType.Product)
				end)
				
				if success and productInfo and robuxLabel then
					robuxLabel.Text = '<font color="#01B757">R$</font>' .. tostring(productInfo.PriceInRobux or "?")
				elseif robuxLabel then
					robuxLabel.Text = '<font color="#01B757">R$</font>?'
				end
			end)
			
			-- Connect buy button
			local robuxConn = robuxBuyButton.Activated:Connect(function()
				self:RequestRobuxPurchase("bot", botInfo.id)
			end)
			table.insert(self.connections, robuxConn)
		elseif robuxBuyButton then
			-- No devProductId, hide or disable button
			robuxBuyButton.Visible = false
		end

		item.Visible = true
		item.Parent = scrollingFrame
	end

	print("[ShopComponent] Populated Bots shop with", #bots, "items")
end

function ShopComponent:ConnectShopPrompt(shopsFolder, stallName, shopType)
	local stall = shopsFolder:WaitForChild(stallName)
	if not stall then
		warn("[ShopComponent] Stall not found:", stallName)
		return
	end

	-- Find the part that contains the prompt
	local promptPart = stall:WaitForChild("PartWithPrompt")
	if not promptPart then
		warn("[ShopComponent] PartWithPrompt not found in:", stallName)
		return
	end

	local prompt = promptPart:WaitForChild("ShopPrompt")
	if not prompt then
		warn("[ShopComponent] ShopPrompt not found in:", stallName)
		return
	end

	self.shopPrompts[shopType] = prompt

	local conn = prompt.Triggered:Connect(function(playerWhoTriggered)
		if playerWhoTriggered == self.player then
			self:OpenShop(shopType)
		end
	end)
	table.insert(self.connections, conn)
end

function ShopComponent:OpenShop(shopType)
	-- Prevent opening if already animating or a shop is open
	if self.isAnimating or self.currentShop then
		return
	end

	local frame = self.shopFrames[shopType]
	if not frame then
		warn("[ShopComponent] Shop frame not found for:", shopType)
		return
	end

	self.isAnimating = true
	self.currentShop = shopType

	-- Enable blur
	if self.blur then
		self.blur.Enabled = true
	end

	-- Animate TopBar out (up)
	if self.topBar then
		local tween = TweenService:Create(self.topBar, TWEEN_INFO, {
			Position = TOPBAR_HIDDEN_POSITION
		})
		tween:Play()
	end

	-- Animate HotBar out (down)
	if self.hotBar then
		local tween = TweenService:Create(self.hotBar, TWEEN_INFO, {
			Position = HOTBAR_HIDDEN_POSITION
		})
		tween:Play()
	end

	-- Show shop frame with scale animation (from center)
	local originalSize = self.originalSizes[shopType]
	frame.Size = UDim2.new(0, 0, 0, 0)
	frame.Visible = true

	local tween = TweenService:Create(frame, TWEEN_INFO, {
		Size = originalSize
	})
	tween:Play()
	tween.Completed:Connect(function()
		self.isAnimating = false
	end)

	print("[ShopComponent] Opened shop:", shopType)
end

function ShopComponent:CloseShop()
	-- Prevent closing if already animating or no shop is open
	if self.isAnimating or not self.currentShop then
		return
	end

	local frame = self.shopFrames[self.currentShop]
	if not frame then
		return
	end

	self.isAnimating = true
	local closingShop = self.currentShop
	self.currentShop = nil

	-- Animate shop frame closing (scale down)
	local tween = TweenService:Create(frame, TWEEN_INFO_CLOSE, {
		Size = UDim2.new(0, 0, 0, 0)
	})
	tween:Play()
	tween.Completed:Connect(function()
		frame.Visible = false
		-- Restore original size for next open
		frame.Size = self.originalSizes[closingShop]
	end)

	-- Animate TopBar back in (down)
	if self.topBar then
		local topBarTween = TweenService:Create(self.topBar, TWEEN_INFO, {
			Position = TOPBAR_VISIBLE_POSITION
		})
		topBarTween:Play()
		topBarTween.Completed:Connect(function()
			self.isAnimating = false
		end)
	else
		self.isAnimating = false
	end

	-- Animate HotBar back in (up)
	if self.hotBar then
		local hotBarTween = TweenService:Create(self.hotBar, TWEEN_INFO, {
			Position = HOTBAR_VISIBLE_POSITION
		})
		hotBarTween:Play()
	end

	-- Disable blur
	if self.blur then
		self.blur.Enabled = false
	end

	print("[ShopComponent] Closed shop:", closingShop)
end

function ShopComponent:GetCurrentShop()
	return self.currentShop
end

function ShopComponent:IsShopOpen()
	return self.currentShop ~= nil
end

function ShopComponent:Cleanup()
	-- Close any open shop
	if self.currentShop then
		local frame = self.shopFrames[self.currentShop]
		if frame then
			frame.Visible = false
		end
		self.currentShop = nil
	end

	-- Disable blur
	if self.blur then
		self.blur.Enabled = false
	end

	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	-- Clear item frame tracking
	self.shopItemFrames = {}

	print("[ShopComponent] Cleaned up")
end

return ShopComponent
