-- ServerScriptService/Modules/Components/PlacementComponent.lua
-- Handles server-side placement validation, spawning, and persistence

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BaseComponent = require(script.Parent.BaseComponent)
local BaseManager = require(ServerScriptService.Systems.BaseManager)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)

-- Visual mesh folders (from ReplicatedStorage)
local itemsFolder = ReplicatedStorage:WaitForChild("Items")
local botsFolder = itemsFolder:WaitForChild("Bots")
local cubesFolder = itemsFolder:WaitForChild("Cubes")

-- Grid configuration
local GRID_CELL_SIZE = 2

local PlacementComponent = setmetatable({}, BaseComponent)
PlacementComponent.__index = PlacementComponent

function PlacementComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, PlacementComponent)

	self.componentName = "PlacementComponent"
	
	-- Grid state: tracks which cells are occupied
	-- Key format: "x,z" -> uuid
	self.occupiedCells = {}
	
	-- Cached references
	self.placementZone = nil
	self.baseModel = nil
	self.placedItemsFolder = nil

	self:Initialize()

	return self
end

function PlacementComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Get base references
	local baseNumber = self.playerServer:GetBaseNumber()
	self.baseModel = BaseManager:GetBaseModel(baseNumber)
	self.placementZone = BaseManager:GetPlacementZone(baseNumber)
	
	if not self.placementZone then
		warn("[PlacementComponent] PlacementZone not found for base", baseNumber)
	end
	
	-- Create or get placed items folder in the base
	if self.baseModel then
		self.placedItemsFolder = self.baseModel:FindFirstChild("PlacedItems")
		if not self.placedItemsFolder then
			self.placedItemsFolder = Instance.new("Folder")
			self.placedItemsFolder.Name = "PlacedItems"
			self.placedItemsFolder.Parent = self.baseModel
		end
	end
	
	-- Listen for placement requests
	local connection = RemoteService:Connect(RemoteDefinitions.Events.PLACE_ITEM, function(player, data)
		if player == self.player then
			self:OnPlaceRequest(data)
		end
	end)
	self:AddConnection(connection)
	
	-- Listen for profile loaded to restore placed items
	local profileConnection = GameEvents.ProfileLoaded.Event:Connect(function(player)
		if player == self.player then
			task.defer(function()
				self:RestorePlacedItems()
			end)
		end
	end)
	self:AddConnection(profileConnection)

	print("[PlacementComponent] Initialized for", self.player.Name)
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

-- Get the mesh/model template from ServerStorage
local function getMeshTemplate(itemType, itemId)
	if itemType == "bot" then
		return botsFolder:FindFirstChild(itemId)
	elseif itemType == "cube" then
		return cubesFolder:FindFirstChild(itemId)
	end
	return nil
end

-- Calculate grid size from mesh bounds (with optional scale)
function PlacementComponent:CalculateGridSize(meshOrModel, scale)
	scale = scale or 1
	
	local boundingBox
	if meshOrModel:IsA("Model") then
		-- For models, get the extents
		local cf, size = meshOrModel:GetBoundingBox()
		boundingBox = size
	else
		boundingBox = meshOrModel.Size
	end
	
	-- Apply scale to bounding box
	boundingBox = boundingBox * scale
	
	return {
		x = math.max(1, math.ceil(boundingBox.X / GRID_CELL_SIZE)),
		z = math.max(1, math.ceil(boundingBox.Z / GRID_CELL_SIZE))
	}
end

-- Convert world position to grid position
function PlacementComponent:WorldToGrid(worldPos)
	if not self.placementZone then
		return nil
	end
	
	-- Get zone bounds (use corner as origin)
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	local zoneOrigin = Vector3.new(
		zonePos.X - zoneSize.X / 2,
		zonePos.Y,
		zonePos.Z - zoneSize.Z / 2
	)
	
	-- Convert to grid coordinates
	local relativeX = worldPos.X - zoneOrigin.X
	local relativeZ = worldPos.Z - zoneOrigin.Z
	
	return {
		x = math.floor(relativeX / GRID_CELL_SIZE),
		z = math.floor(relativeZ / GRID_CELL_SIZE)
	}
end

-- Convert world position to base-relative position (for storage)
function PlacementComponent:WorldToRelative(worldPos)
	if not self.placementZone then
		return nil
	end
	
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	
	-- Use corner as origin (consistent with WorldToGrid)
	local zoneOrigin = Vector3.new(
		zonePos.X - zoneSize.X / 2,
		zonePos.Y,
		zonePos.Z - zoneSize.Z / 2
	)
	
	return {
		x = worldPos.X - zoneOrigin.X,
		y = worldPos.Y - zoneOrigin.Y,
		z = worldPos.Z - zoneOrigin.Z
	}
end

-- Convert base-relative position to world position (for restoration)
function PlacementComponent:RelativeToWorld(relativePos)
	if not self.placementZone then
		return nil
	end
	
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	
	-- Use corner as origin (consistent with WorldToGrid)
	local zoneOrigin = Vector3.new(
		zonePos.X - zoneSize.X / 2,
		zonePos.Y,
		zonePos.Z - zoneSize.Z / 2
	)
	
	return Vector3.new(
		zoneOrigin.X + relativePos.x,
		zoneOrigin.Y + relativePos.y,
		zoneOrigin.Z + relativePos.z
	)
end

-- Convert grid position to world position (center of cell)
function PlacementComponent:GridToWorld(gridPos)
	if not self.placementZone then
		return nil
	end
	
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	local zoneOrigin = Vector3.new(
		zonePos.X - zoneSize.X / 2,
		zonePos.Y,
		zonePos.Z - zoneSize.Z / 2
	)
	
	-- Get world position (center of cell, on top of zone surface)
	return Vector3.new(
		zoneOrigin.X + (gridPos.x * GRID_CELL_SIZE) + (GRID_CELL_SIZE / 2),
		zonePos.Y + (self.placementZone.Size.Y / 2),  -- Top of zone
		zoneOrigin.Z + (gridPos.z * GRID_CELL_SIZE) + (GRID_CELL_SIZE / 2)
	)
end

-- Get all cells that would be occupied by an item at a given position (CENTERED on gridPos)
function PlacementComponent:GetOccupiedCellKeys(gridPos, gridSize, rotation)
	local cells = {}
	local sizeX = gridSize.x
	local sizeZ = gridSize.z
	
	-- Swap dimensions if rotated 90 or 270 degrees
	if rotation == 90 or rotation == 270 then
		sizeX, sizeZ = sizeZ, sizeX
	end
	
	-- Center the cell marking on gridPos (not corner-based)
	local halfX = math.floor((sizeX - 1) / 2)
	local halfZ = math.floor((sizeZ - 1) / 2)
	
	for dx = -halfX, sizeX - 1 - halfX do
		for dz = -halfZ, sizeZ - 1 - halfZ do
			local key = (gridPos.x + dx) .. "," .. (gridPos.z + dz)
			table.insert(cells, key)
		end
	end
	
	return cells
end

-- Check if all cells are free
function PlacementComponent:AreCellsFree(gridPos, gridSize, rotation)
	local cellKeys = self:GetOccupiedCellKeys(gridPos, gridSize, rotation)
	
	for _, key in ipairs(cellKeys) do
		if self.occupiedCells[key] then
			return false
		end
	end
	
	return true
end

-- Check if the ENTIRE item footprint is inside PlacementZone bounds
function PlacementComponent:IsInsidePlacementZone(worldPos, gridSize, rotation)
	if not self.placementZone then
		return false
	end
	
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	
	local minX = zonePos.X - zoneSize.X / 2
	local maxX = zonePos.X + zoneSize.X / 2
	local minZ = zonePos.Z - zoneSize.Z / 2
	local maxZ = zonePos.Z + zoneSize.Z / 2
	
	-- If no gridSize provided, just check center point (backwards compatibility)
	if not gridSize then
		return worldPos.X >= minX and worldPos.X <= maxX and
		       worldPos.Z >= minZ and worldPos.Z <= maxZ
	end
	
	-- Calculate item half-extents based on grid size
	local sizeX = gridSize.x
	local sizeZ = gridSize.z
	
	-- Swap dimensions if rotated 90 or 270 degrees
	if rotation == 90 or rotation == 270 then
		sizeX, sizeZ = sizeZ, sizeX
	end
	
	-- Calculate world-space half-extents
	local halfExtentX = (sizeX * GRID_CELL_SIZE) / 2
	local halfExtentZ = (sizeZ * GRID_CELL_SIZE) / 2
	
	-- Check all four corners of the item footprint
	local itemMinX = worldPos.X - halfExtentX
	local itemMaxX = worldPos.X + halfExtentX
	local itemMinZ = worldPos.Z - halfExtentZ
	local itemMaxZ = worldPos.Z + halfExtentZ
	
	return itemMinX >= minX and itemMaxX <= maxX and
	       itemMinZ >= minZ and itemMaxZ <= maxZ
end

-- Mark cells as occupied
function PlacementComponent:OccupyCells(gridPos, gridSize, rotation, uuid)
	local cellKeys = self:GetOccupiedCellKeys(gridPos, gridSize, rotation)
	
	for _, key in ipairs(cellKeys) do
		self.occupiedCells[key] = uuid
	end
end

-- Free cells (for removal)
function PlacementComponent:FreeCells(uuid)
	for key, occupantUUID in pairs(self.occupiedCells) do
		if occupantUUID == uuid then
			self.occupiedCells[key] = nil
		end
	end
end

-- Spawn the actual item in the world
function PlacementComponent:SpawnItem(itemType, itemId, uuid, worldPos, rotation)
	local template = getMeshTemplate(itemType, itemId)
	if not template then
		warn("[PlacementComponent] Mesh template not found:", itemType, itemId)
		return nil
	end
	
	-- Get item data for scale
	local itemData = getItemData(itemType, itemId)
	local scale = itemData and itemData.scale or 1
	
	local item = template:Clone()
	item.Name = itemId .. "_" .. uuid:sub(1, 8)
	item:SetAttribute("ItemType", itemType)
	item:SetAttribute("ItemId", itemId)
	item:SetAttribute("UUID", uuid)
	item:SetAttribute("OwnerUserId", self.player.UserId)
	
	-- Apply scale first (needed to calculate correct height offset)
	local rotationCFrame = CFrame.Angles(0, math.rad(rotation), 0)
	
	if item:IsA("Model") then
		-- Scale model by scaling all parts
		for _, part in ipairs(item:GetDescendants()) do
			if part:IsA("BasePart") then
				part.Size = part.Size * scale
				part.Anchored = true
			end
		end
		
		-- Calculate height offset from scaled bounding box
		local _, boundingSize = item:GetBoundingBox()
		local heightOffset = boundingSize.Y / 2
		local adjustedPos = Vector3.new(worldPos.X, worldPos.Y + heightOffset, worldPos.Z)
		
		-- Position after scaling with height offset
		local pivotCFrame = CFrame.new(adjustedPos) * rotationCFrame
		item:PivotTo(pivotCFrame)
	else
		-- Single MeshPart - scale first
		item.Size = item.Size * scale
		
		-- Calculate height offset from scaled size
		local heightOffset = item.Size.Y / 2
		local adjustedPos = Vector3.new(worldPos.X, worldPos.Y + heightOffset, worldPos.Z)
		
		item.CFrame = CFrame.new(adjustedPos) * rotationCFrame
		item.Anchored = true
	end
	
	item.Parent = self.placedItemsFolder
	
	return item
end

-- Handle placement request from client
function PlacementComponent:OnPlaceRequest(data)
	local itemType = data.itemType
	local itemId = data.itemId
	local uuid = data.uuid
	local worldPos = data.worldPos
	local rotation = data.rotation or 0
	
	-- Validate input
	if not itemType or not itemId or not uuid or not worldPos then
		self:SendResult(false, "Invalid placement data")
		return
	end
	
	-- Convert world position to Vector3 if needed
	if typeof(worldPos) == "table" then
		worldPos = Vector3.new(worldPos.x or worldPos.X, worldPos.y or worldPos.Y, worldPos.z or worldPos.Z)
	end
	
	-- Get mesh template and item data (needed for bounds check)
	local template = getMeshTemplate(itemType, itemId)
	if not template then
		self:SendResult(false, "Item mesh not found")
		return
	end
	
	-- Get scale from item data
	local itemData = getItemData(itemType, itemId)
	local scale = itemData and itemData.scale or 1
	
	local gridSize = self:CalculateGridSize(template, scale)
	
	-- Check if ENTIRE item footprint is inside PlacementZone
	if not self:IsInsidePlacementZone(worldPos, gridSize, rotation) then
		self:SendResult(false, "Position outside placement zone")
		return
	end
	
	-- Verify player owns this item in inventory
	local inventoryComponent = self.playerServer:GetComponent("Inventory")
	if not inventoryComponent then
		self:SendResult(false, "Inventory not available")
		return
	end
	
	local itemEntry = inventoryComponent:GetItemByUUID(itemType, uuid)
	if not itemEntry then
		self:SendResult(false, "Item not found in inventory")
		return
	end
	
	local gridPos = self:WorldToGrid(worldPos)
	
	if not gridPos then
		self:SendResult(false, "Invalid grid position")
		return
	end
	
	-- Check if cells are free
	if not self:AreCellsFree(gridPos, gridSize, rotation) then
		self:SendResult(false, "Space is occupied")
		return
	end
	
	-- All validations passed - execute placement
	
	-- 1. Remove from inventory
	inventoryComponent:RemoveItem(itemType, uuid)
	
	-- 2. Remove tool from player's backpack
	local backpack = self.player:FindFirstChild("Backpack")
	local character = self.player.Character
	if backpack then
		for _, tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") and tool:GetAttribute("UUID") == uuid then
				tool:Destroy()
				break
			end
		end
	end
	if character then
		for _, tool in ipairs(character:GetChildren()) do
			if tool:IsA("Tool") and tool:GetAttribute("UUID") == uuid then
				tool:Destroy()
				break
			end
		end
	end
	
	-- 3. Spawn item in world
	local spawnedItem = self:SpawnItem(itemType, itemId, uuid, worldPos, rotation)
	if not spawnedItem then
		-- Rollback - add item back to inventory
		inventoryComponent:AddItem(itemType, itemId)
		self:SendResult(false, "Failed to spawn item")
		return
	end
	
	-- 4. Mark cells as occupied
	self:OccupyCells(gridPos, gridSize, rotation, uuid)
	
	-- 5. Save to profile
	local profile = self:GetProfile()
	if profile then
		-- Convert to base-relative position for storage
		local relativePos = self:WorldToRelative(worldPos)
		
		local placedEntry = {
			itemId = itemId,
			uuid = uuid,
			position = relativePos,  -- Now relative, not absolute
			rotation = rotation,
			isRelative = true,  -- Flag to indicate new format
		}
		
		if itemType == "bot" then
			table.insert(profile.placedItems.bots, placedEntry)
		elseif itemType == "cube" then
			table.insert(profile.placedItems.cubes, placedEntry)
		end
	end
	
	-- 6. Fire ItemPlaced event for other components
	GameEvents.ItemPlaced:Fire(self.player, itemType, spawnedItem, uuid)
	
	-- 7. Send success result with item info for notification
	self:SendResult(true, "Item placed successfully", itemType, itemId)
	
	print("[PlacementComponent] Placed", itemType, itemId, "at", worldPos, "for", self.player.Name)
end

-- Send placement result to client
function PlacementComponent:SendResult(success, message, itemType, itemId)
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.PLACE_ITEM_RESULT, {
		success = success,
		message = message,
		itemType = itemType,
		itemId = itemId,
	})
end

-- Restore placed items from profile (called on profile load)
function PlacementComponent:RestorePlacedItems()
	local profile = self:GetProfile()
	if not profile then
		warn("[PlacementComponent] Cannot restore - profile not loaded")
		return
	end
	
	local restoredCount = 0
	local returnedToInventoryCount = 0
	
	-- Get inventory component for returning items
	local inventoryComponent = self.playerServer:GetComponent("Inventory")
	
	-- Helper function to restore a single item
	local function restoreItem(itemType, entry, index, placedItemsList)
		local worldPos
		local needsMigration = false
		
		if entry.isRelative then
			-- New format: convert relative to world position
			worldPos = self:RelativeToWorld(entry.position)
		else
			-- Old format (absolute position) - needs migration
			worldPos = Vector3.new(entry.position.x, entry.position.y, entry.position.z)
			needsMigration = true
			
			-- Check if old absolute position is inside current base's PlacementZone
			if not self:IsInsidePlacementZone(worldPos) then
				-- Position is on a different base - return item to inventory with tool (preserve UUID)
				if inventoryComponent then
					inventoryComponent:AddItemWithTool(itemType, entry.itemId, entry.uuid)
					returnedToInventoryCount = returnedToInventoryCount + 1
					print("[PlacementComponent] Returned", itemType, entry.itemId, "to inventory (was on different base), preserved UUID:", entry.uuid)
				end
				return false  -- Mark for removal from placedItems
			end
		end
		
		if not worldPos then
			warn("[PlacementComponent] Could not determine world position for item:", entry.itemId)
			return false
		end
		
		local rotation = entry.rotation or 0
		
		local item = self:SpawnItem(itemType, entry.itemId, entry.uuid, worldPos, rotation)
		if item then
			-- Rebuild occupied cells
			local template = getMeshTemplate(itemType, entry.itemId)
			if template then
				local itemData = getItemData(itemType, entry.itemId)
				local scale = itemData and itemData.scale or 1
				
				local gridSize = self:CalculateGridSize(template, scale)
				local gridPos = self:WorldToGrid(worldPos)
				if gridPos then
					self:OccupyCells(gridPos, gridSize, rotation, entry.uuid)
				end
			end
			
			-- Migrate old format to new format
			if needsMigration then
				local relativePos = self:WorldToRelative(worldPos)
				entry.position = relativePos
				entry.isRelative = true
				print("[PlacementComponent] Migrated", itemType, entry.itemId, "to relative position format")
			end
			
			restoredCount = restoredCount + 1
			return true  -- Keep in placedItems
		end
		
		-- Failed to spawn - return to inventory to prevent data loss
		if inventoryComponent then
			inventoryComponent:AddItemWithTool(itemType, entry.itemId, entry.uuid)
			returnedToInventoryCount = returnedToInventoryCount + 1
			warn("[PlacementComponent] Failed to spawn", itemType, entry.itemId, "- returned to inventory, preserved UUID:", entry.uuid)
		else
			warn("[PlacementComponent] Failed to spawn", itemType, entry.itemId, "and could not return to inventory - item lost!")
		end
		return false  -- Remove from placedItems (now in inventory)
	end
	
	-- Restore bots (iterate backwards to safely remove entries)
	local botsToRemove = {}
	for i, entry in ipairs(profile.placedItems.bots or {}) do
		if not restoreItem("bot", entry, i, profile.placedItems.bots) then
			table.insert(botsToRemove, i)
		end
	end
	-- Remove failed/migrated entries (in reverse order to preserve indices)
	for i = #botsToRemove, 1, -1 do
		table.remove(profile.placedItems.bots, botsToRemove[i])
	end
	
	-- Restore cubes (iterate backwards to safely remove entries)
	local cubesToRemove = {}
	for i, entry in ipairs(profile.placedItems.cubes or {}) do
		if not restoreItem("cube", entry, i, profile.placedItems.cubes) then
			table.insert(cubesToRemove, i)
		end
	end
	-- Remove failed/migrated entries (in reverse order to preserve indices)
	for i = #cubesToRemove, 1, -1 do
		table.remove(profile.placedItems.cubes, cubesToRemove[i])
	end
	
	print("[PlacementComponent] Restored", restoredCount, "placed items for", self.player.Name)
	if returnedToInventoryCount > 0 then
		print("[PlacementComponent] Returned", returnedToInventoryCount, "items to inventory (base changed)")
		-- Notify client that items were returned to inventory
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.ITEMS_RETURNED, {
			count = returnedToInventoryCount,
		})
	end
	
	-- Fire ItemsRestored event so other components (e.g., DataFarmComponent) know items are ready
	GameEvents.ItemsRestored:Fire(self.player)
end

-- Cleanup placed items when player leaves
function PlacementComponent:Cleanup()
	-- Destroy all placed items in the world
	if self.placedItemsFolder then
		self.placedItemsFolder:ClearAllChildren()
	end
	
	self.occupiedCells = {}
	self.placementZone = nil
	self.baseModel = nil
	self.placedItemsFolder = nil
	
	BaseComponent.Cleanup(self)
end

return PlacementComponent
