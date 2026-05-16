-- ServerScriptService/Modules/Components/InventoryComponent.lua
-- Manages player inventory persistence and tool restoration
-- Tools are invisible "tokens" - visuals are handled by PlacementController

local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseComponent = require(script.Parent.BaseComponent)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)

-- Tool templates (invisible tokens)
local toolsFolder = ServerStorage:WaitForChild("Tools")
local BotToolTemplate = toolsFolder:WaitForChild("BotToolTemplate")
local CubeToolTemplate = toolsFolder:WaitForChild("CubeToolTemplate")

local InventoryComponent = setmetatable({}, BaseComponent)
InventoryComponent.__index = InventoryComponent

function InventoryComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, InventoryComponent)

	self.componentName = "InventoryComponent"
	self.toolsRestored = false

	self:Initialize()

	return self
end

function InventoryComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Listen for profile loaded event to restore tools
	local connection = GameEvents.ProfileLoaded.Event:Connect(function(player)
		if player == self.player then
			self:OnProfileLoaded()
		end
	end)
	self:AddConnection(connection)

	print("[InventoryComponent] Initialized for", self.player.Name)
end

-- Called when profile is loaded
function InventoryComponent:OnProfileLoaded()
	if self.toolsRestored then
		return
	end

	task.spawn(function()
		-- Wait for character to be fully loaded before restoring tools
		-- Tools added before character exists may not replicate correctly
		local character = self.player.Character or self.player.CharacterAdded:Wait()
		character:WaitForChild("Humanoid")
		
		self:RestoreTools()
	end)
end

-- Generate a unique UUID for item instances
function InventoryComponent:GenerateUUID()
	return HttpService:GenerateGUID(false)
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

-- Add an item to the player's inventory
-- @param itemType: "bot" or "cube"
-- @param itemId: The item's id (e.g., "bot1", "cube2")
-- @param existingUUID: (optional) Use this UUID instead of generating a new one
-- @return uuid: The unique identifier for this item instance
function InventoryComponent:AddItem(itemType, itemId, existingUUID)
	local profile = self:GetProfile()
	if not profile then
		warn("[InventoryComponent] Cannot add item - profile not loaded")
		return nil
	end

	-- Use existing UUID or generate a new one
	local uuid = existingUUID or self:GenerateUUID()

	-- Create item entry
	local itemEntry = {
		itemId = itemId,
		uuid = uuid,
	}

	-- Add to appropriate inventory array
	if itemType == "bot" then
		table.insert(profile.inventory.bots, itemEntry)
	elseif itemType == "cube" then
		table.insert(profile.inventory.cubes, itemEntry)
	else
		warn("[InventoryComponent] Invalid item type:", itemType)
		return nil
	end

	print("[InventoryComponent] Added item:", itemType, itemId, "uuid:", uuid)
	return uuid
end

-- Add an item to inventory AND create its tool in the player's backpack
-- Use this when items need to be immediately usable (e.g., returned from placement)
-- @param itemType: "bot" or "cube"
-- @param itemId: The item's id (e.g., "bot1", "cube2")
-- @param existingUUID: (optional) Use this UUID instead of generating a new one
-- @return Tool: The created tool, or nil if failed
function InventoryComponent:AddItemWithTool(itemType, itemId, existingUUID)
	-- First add to inventory
	local uuid = self:AddItem(itemType, itemId, existingUUID)
	if not uuid then
		return nil
	end
	
	-- Get backpack
	local backpack = self.player:FindFirstChild("Backpack")
	if not backpack then
		warn("[InventoryComponent] Backpack not found for", self.player.Name)
		return nil
	end
	
	-- Create tool and add to backpack
	local tool = self:CreateTool(itemType, itemId, uuid)
	if tool then
		tool.Parent = backpack
		print("[InventoryComponent] Added item with tool:", itemType, itemId, "uuid:", uuid)
		return tool
	end
	
	warn("[InventoryComponent] Failed to create tool for:", itemType, itemId)
	return nil
end

-- Remove an item from the player's inventory by UUID
-- @param itemType: "bot" or "cube"
-- @param uuid: The unique identifier of the item to remove
-- @return boolean: Whether the item was found and removed
function InventoryComponent:RemoveItem(itemType, uuid)
	local profile = self:GetProfile()
	if not profile then
		warn("[InventoryComponent] Cannot remove item - profile not loaded")
		return false
	end

	local inventory
	if itemType == "bot" then
		inventory = profile.inventory.bots
	elseif itemType == "cube" then
		inventory = profile.inventory.cubes
	else
		warn("[InventoryComponent] Invalid item type:", itemType)
		return false
	end

	-- Find and remove the item
	for i, item in ipairs(inventory) do
		if item.uuid == uuid then
			table.remove(inventory, i)
			print("[InventoryComponent] Removed item:", itemType, "uuid:", uuid)
			return true
		end
	end

	warn("[InventoryComponent] Item not found:", itemType, "uuid:", uuid)
	return false
end

-- Get an item entry by UUID
-- @param itemType: "bot" or "cube"
-- @param uuid: The unique identifier
-- @return table: The item entry or nil
function InventoryComponent:GetItemByUUID(itemType, uuid)
	local profile = self:GetProfile()
	if not profile then
		return nil
	end

	local inventory
	if itemType == "bot" then
		inventory = profile.inventory.bots
	elseif itemType == "cube" then
		inventory = profile.inventory.cubes
	else
		return nil
	end

	for _, item in ipairs(inventory) do
		if item.uuid == uuid then
			return item
		end
	end

	return nil
end

-- Get all items of a specific type
-- @param itemType: "bot" or "cube"
-- @return array: Array of {itemId, uuid} entries
function InventoryComponent:GetItems(itemType)
	local profile = self:GetProfile()
	if not profile then
		return {}
	end

	if itemType == "bot" then
		return profile.inventory.bots or {}
	elseif itemType == "cube" then
		return profile.inventory.cubes or {}
	end

	return {}
end

-- Create a tool from an inventory item (invisible token)
-- @param itemType: "bot" or "cube"
-- @param itemId: The item's id
-- @param uuid: The unique identifier for this instance
-- @return Tool: The created tool, or nil if failed
function InventoryComponent:CreateTool(itemType, itemId, uuid)
	local itemData = getItemData(itemType, itemId)
	if not itemData then
		warn("[InventoryComponent] Item data not found:", itemType, itemId)
		return nil
	end

	-- Get appropriate template
	local template = (itemType == "bot") and BotToolTemplate or CubeToolTemplate

	-- Clone and configure tool (invisible token)
	local newTool = template:Clone()
	newTool.Name = itemData.displayName
	newTool.ToolTip = itemData.displayName
	newTool.TextureId = itemData.imageId or ""
	newTool:SetAttribute("ItemId", itemId)
	newTool:SetAttribute("ItemType", itemType)
	newTool:SetAttribute("UUID", uuid)

	-- Tool is invisible - PlacementController handles visuals
	return newTool
end

-- Restore all tools from saved inventory data
function InventoryComponent:RestoreTools()
	print("[InventoryComponent] RestoreTools called for", self.player.Name)
	
	if self.toolsRestored then
		print("[InventoryComponent] Already restored, skipping")
		return
	end

	local profile = self:GetProfile()
	if not profile then
		warn("[InventoryComponent] Cannot restore tools - profile not loaded")
		return
	end
	
	local backpack = self.player:FindFirstChild("Backpack")
	if not backpack then
		warn("[InventoryComponent] Backpack not found for", self.player.Name)
		return
	end
	
	-- Debug: Print backpack identity
	print("[InventoryComponent] Using Backpack:", backpack:GetFullName())
	print("[InventoryComponent] Player:", self.player.Name, "UserId:", self.player.UserId)
	print("[InventoryComponent] Character:", self.player.Character and self.player.Character:GetFullName() or "nil")
	--print("[InventoryComponent] Inventory has", botsCount, "bots and", cubesCount, "cubes")

	local restoredCount = 0

	-- Restore bots
	for _, item in ipairs(profile.inventory.bots or {}) do
		print("[InventoryComponent] Creating bot tool:", item.itemId, "uuid:", item.uuid)
		local tool = self:CreateTool("bot", item.itemId, item.uuid)
		if tool then
			tool.Parent = backpack
			restoredCount = restoredCount + 1
			print("[InventoryComponent] Added tool to backpack:", tool.Name)
		else
			warn("[InventoryComponent] Failed to create bot tool:", item.itemId)
		end
	end

	-- Restore cubes
	for _, item in ipairs(profile.inventory.cubes or {}) do
		print("[InventoryComponent] Creating cube tool:", item.itemId, "uuid:", item.uuid)
		local tool = self:CreateTool("cube", item.itemId, item.uuid)
		if tool then
			tool.Parent = backpack
			restoredCount = restoredCount + 1
			print("[InventoryComponent] Added tool to backpack:", tool.Name)
		else
			warn("[InventoryComponent] Failed to create cube tool:", item.itemId)
		end
	end

	self.toolsRestored = true
	print("[InventoryComponent] Restored", restoredCount, "tools for", self.player.Name)
	print("[InventoryComponent] Backpack now has", #backpack:GetChildren(), "children")
end

-- Cleanup
function InventoryComponent:Cleanup()
	self.toolsRestored = false
	BaseComponent.Cleanup(self)
end

return InventoryComponent
