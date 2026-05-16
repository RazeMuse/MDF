-- ReplicatedStorage/Modules/LocalComponents/PlacementController.lua
-- Handles client-side placement preview, input, and validation

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)
local NotificationComponent = require(ReplicatedStorage.Modules.LocalComponents.NotificationComponent)

-- Configuration
local GRID_CELL_SIZE = 2
local MAX_PLACEMENT_DISTANCE = 100
local PREVIEW_TRANSPARENCY = 0.3
local OVERLAY_TRANSPARENCY = 0.6
local VALID_COLOR = Color3.fromRGB(0, 255, 0)   -- Green
local INVALID_COLOR = Color3.fromRGB(255, 0, 0) -- Red

-- Smoothing and input configuration
local LERP_SPEED = 15  -- How fast preview follows target (higher = faster)
local MIN_RAY_ANGLE = 10  -- Minimum angle (degrees) from horizontal to accept raycast

-- Get item data by type and id
local function getItemData(itemType, itemId)
	if itemType == "bot" then
		return BotData.GetById(itemId)
	elseif itemType == "cube" then
		return CubeData.GetById(itemId)
	end
	return nil
end

local PlacementController = {}
PlacementController.__index = PlacementController

function PlacementController.new(playerClient)
	local self = setmetatable({}, PlacementController)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- Placement state
	self.isPlacementMode = false
	self.equippedTool = nil
	self.itemType = nil
	self.itemId = nil
	self.uuid = nil
	self.rotation = 0  -- 0, 90, 180, 270 degrees
	self.itemScale = 1  -- Scale from item data

	-- Preview
	self.previewModel = nil
	self.previewParts = {}  -- All BaseParts in the preview
	self.overlayBox = nil   -- Semi-transparent overlay for valid/invalid indication
	self.isValidPlacement = false

	-- Cached references
	self.placementZone = nil
	self.camera = Workspace.CurrentCamera
	self.mouse = self.player:GetMouse()

	-- Grid size (calculated from mesh)
	self.gridSize = {x = 1, z = 1}
	
	-- Smoothing state
	self.targetPosition = nil      -- Target grid position (snapped)
	self.displayPosition = nil     -- Current displayed position (lerped)
	
	-- Touch/input state (for mobile)
	self.isTouching = false        -- Is finger currently down
	self.lastValidPosition = nil   -- Last valid placement position
	
	-- Mobile UI references
	self.isMobile = UserInputService.TouchEnabled
	self.mobilePlacementBar = nil
	self.rotateButton = nil
	self.placeButton = nil
	
	-- PC hint tracking (show once per session)
	self.hasShownPlacementHint = false
	
	self:Initialize()
	return self
end

function PlacementController:Initialize()
	-- Get placement zone for player's base
	self:CachePlacementZone()
	
	-- Setup mobile UI if on mobile device
	if self.isMobile then
		self:SetupMobilePlacementUI()
	end

	-- Listen for tool equip/unequip
	self.player.CharacterAdded:Connect(function(character)
		self:SetupCharacterListeners(character)
	end)

	if self.player.Character then
		self:SetupCharacterListeners(self.player.Character)
	end

	-- Listen for rotation input (R key)
	local inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end

		if self.isPlacementMode and input.KeyCode == Enum.KeyCode.R then
			self:Rotate()
		end
	end)
	table.insert(self.connections, inputConn)

	-- Listen for placement click (desktop only - mobile uses PlaceButton)
	local clickConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end

		if self.isPlacementMode then
			-- Only place on mouse click (desktop), not touch (mobile)
			if input.UserInputType == Enum.UserInputType.MouseButton1 and not self.isMobile then
				self:AttemptPlace()
			end
		end
	end)
	table.insert(self.connections, clickConn)
	
	-- Track touch state for mobile (touch began)
	local touchBeganConn = UserInputService.TouchStarted:Connect(function(touch, gameProcessed)
		if gameProcessed then return end
		if self.isPlacementMode then
			self.isTouching = true
		end
	end)
	table.insert(self.connections, touchBeganConn)
	
	-- Track touch state for mobile (touch ended)
	local touchEndedConn = UserInputService.TouchEnded:Connect(function(touch, gameProcessed)
		if self.isPlacementMode then
			self.isTouching = false
		end
	end)
	table.insert(self.connections, touchEndedConn)
	
	-- Track mouse state for desktop
	local mouseDownConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self.isTouching = true
		end
	end)
	table.insert(self.connections, mouseDownConn)
	
	local mouseUpConn = UserInputService.InputEnded:Connect(function(input, gameProcessed)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self.isTouching = false
		end
	end)
	table.insert(self.connections, mouseUpConn)

	-- Listen for placement result from server
	local resultConn = RemoteService:Connect(RemoteDefinitions.Events.PLACE_ITEM_RESULT, function(result)
		self:OnPlacementResult(result)
	end)
	table.insert(self.connections, resultConn)

	print("[PlacementController] Initialized")
end

-- Setup mobile placement UI (rotate and place buttons)
function PlacementController:SetupMobilePlacementUI()
	local playerGui = self.player:WaitForChild("PlayerGui")
	local mainGUI = playerGui:WaitForChild("MainGUI")
	
	self.mobilePlacementBar = mainGUI:FindFirstChild("MobilePlacementBar")
	if not self.mobilePlacementBar then
		warn("[PlacementController] MobilePlacementBar not found in MainGUI")
		return
	end
	
	self.rotateButton = self.mobilePlacementBar:FindFirstChild("RotateButton")
	self.placeButton = self.mobilePlacementBar:FindFirstChild("PlaceButton")
	
	-- Connect rotate button
	if self.rotateButton then
		local rotateConn = self.rotateButton.MouseButton1Click:Connect(function()
			if self.isPlacementMode then
				self:Rotate()
			end
		end)
		table.insert(self.connections, rotateConn)
	else
		warn("[PlacementController] RotateButton not found")
	end
	
	-- Connect place button
	if self.placeButton then
		local placeConn = self.placeButton.MouseButton1Click:Connect(function()
			if self.isPlacementMode then
				self:AttemptPlace()
			end
		end)
		table.insert(self.connections, placeConn)
	else
		warn("[PlacementController] PlaceButton not found")
	end
	
	-- Ensure bar is hidden initially
	self.mobilePlacementBar.Visible = false
	
	print("[PlacementController] Mobile placement UI setup complete")
end

-- Called by PlayerClient when SYNC_INITIAL_DATA is received
function PlacementController:OnInitialDataSynced(data)
	if data.baseNumber then
		self:CachePlacementZone()
	end
end

-- Setup listeners for character (tool equip/unequip)
function PlacementController:SetupCharacterListeners(character)
	-- Listen for tools being equipped (moved to character)
	local childAddedConn = character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			self:OnToolEquipped(child)
		end
	end)
	table.insert(self.connections, childAddedConn)

	-- Listen for tools being unequipped (removed from character)
	local childRemovedConn = character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") and child == self.equippedTool then
			self:OnToolUnequipped()
		end
	end)
	table.insert(self.connections, childRemovedConn)

	-- Check if a tool is already equipped
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			self:OnToolEquipped(child)
			break
		end
	end
end

-- Cache the PlacementZone part
function PlacementController:CachePlacementZone()
	local baseNumber = self.playerClient:GetBaseNumber()
	if not baseNumber then
		return
	end

	local basesFolder = Workspace:FindFirstChild("Bases")
	if basesFolder then
		local baseModel = basesFolder:FindFirstChild("Base" .. baseNumber)
		if baseModel then
			self.placementZone = baseModel:FindFirstChild("PlacementZone")
		end
	end
end


-- Tool equipped - enter placement mode
function PlacementController:OnToolEquipped(tool)
	local itemType = tool:GetAttribute("ItemType")
	local itemId = tool:GetAttribute("ItemId")
	local uuid = tool:GetAttribute("UUID")

	if not itemType or not itemId or not uuid then
		return  -- Not a placement tool
	end

	self.equippedTool = tool
	self.itemType = itemType
	self.itemId = itemId
	self.uuid = uuid
	self.rotation = 0
	
	-- Get scale from item data
	local itemData = getItemData(itemType, itemId)
	self.itemScale = itemData and itemData.scale or 1
	
	-- Reset smoothing state
	self.targetPosition = nil
	self.displayPosition = nil
	self.lastValidPosition = nil
	self.isTouching = false

	-- Create preview
	self:CreatePreview()

	-- Start update loop
	self.isPlacementMode = true
	self:StartUpdateLoop()
	
	-- Show mobile placement bar if on mobile, or show PC hint once per session
	if self.isMobile and self.mobilePlacementBar then
		self.mobilePlacementBar.Visible = true
	elseif not self.isMobile and not self.hasShownPlacementHint then
		-- Show PC controls hint (once per session)
		self.hasShownPlacementHint = true
		local nc = NotificationComponent.GetInstance()
		if nc then
			nc:ShowToast("R to rotate • Click to place", "warning")
		end
	end

	print("[PlacementController] Entered placement mode:", itemType, itemId, "scale:", self.itemScale)
end

-- Tool unequipped - exit placement mode
function PlacementController:OnToolUnequipped()
	self.isPlacementMode = false
	self:StopUpdateLoop()
	self:DestroyPreview()

	self.equippedTool = nil
	self.itemType = nil
	self.itemId = nil
	self.uuid = nil
	self.rotation = 0
	self.itemScale = 1
	
	-- Reset smoothing state
	self.targetPosition = nil
	self.displayPosition = nil
	self.lastValidPosition = nil
	self.isTouching = false
	
	-- Hide mobile placement bar if on mobile
	if self.isMobile and self.mobilePlacementBar then
		self.mobilePlacementBar.Visible = false
	end

	print("[PlacementController] Exited placement mode")
end

-- Create the preview mesh
function PlacementController:CreatePreview()
	if self.previewModel then
		self:DestroyPreview()
	end

	-- Find the mesh template in ReplicatedStorage
	local meshTemplate = self:GetMeshTemplate()
	if not meshTemplate then
		warn("[PlacementController] Could not find mesh template for:", self.itemType, self.itemId)
		return
	end

	-- Clone the template
	self.previewModel = meshTemplate:Clone()
	self.previewModel.Name = "PlacementPreview"

	-- Setup all parts in the preview and apply scaling
	self.previewParts = {}
	local scale = self.itemScale

	if self.previewModel:IsA("Model") then
		-- Scale all parts in the model
		for _, part in ipairs(self.previewModel:GetDescendants()) do
			if part:IsA("BasePart") then
				part.Size = part.Size * scale
				part.Anchored = true
				part.CanCollide = false
				part.Transparency = PREVIEW_TRANSPARENCY
				part.CastShadow = false
				table.insert(self.previewParts, part)
			end
		end
	else
		-- Single MeshPart - scale and setup
		self.previewModel.Size = self.previewModel.Size * scale
		self.previewModel.Anchored = true
		self.previewModel.CanCollide = false
		self.previewModel.Transparency = PREVIEW_TRANSPARENCY
		self.previewModel.CastShadow = false
		table.insert(self.previewParts, self.previewModel)
	end

	-- Calculate grid size from SCALED mesh
	self.gridSize = self:CalculateGridSize(self.previewModel)

	-- Create overlay box for valid/invalid indication
	self:CreateOverlayBox()

	self.previewModel.Parent = Workspace
end

-- Create the overlay box for placement feedback
function PlacementController:CreateOverlayBox()
	-- Get bounding box of the preview
	local boundingSize
	local boundingCFrame
	
	if self.previewModel:IsA("Model") then
		boundingCFrame, boundingSize = self.previewModel:GetBoundingBox()
	else
		boundingSize = self.previewModel.Size
		boundingCFrame = self.previewModel.CFrame
	end
	
	-- Create overlay part with larger offset for visibility
	local overlay = Instance.new("Part")
	overlay.Name = "PlacementOverlay"
	overlay.Size = boundingSize + Vector3.new(1, 1, 1)  -- 1 stud offset for visibility
	overlay.CFrame = boundingCFrame
	overlay.Anchored = true
	overlay.CanCollide = false
	overlay.Transparency = 0.5
	overlay.Color = VALID_COLOR
	overlay.Material = Enum.Material.Neon  -- Neon glows and shows color well
	overlay.CastShadow = false
	overlay.Parent = Workspace  -- Parent to workspace, not preview (so it renders on top)
	
	self.overlayBox = overlay
end

-- Get mesh template from the correct location
function PlacementController:GetMeshTemplate()
	-- Try ReplicatedStorage first (if meshes are there)
	local repStorage = ReplicatedStorage:FindFirstChild("Items")
	if repStorage then
		local folder = (self.itemType == "bot") and repStorage:FindFirstChild("Bots") or repStorage:FindFirstChild("Cubes")
		if folder then
			local template = folder:FindFirstChild(self.itemId)
			if template then
				return template
			end
		end
	end

	-- Fallback: Look in Workspace.Bases for an existing placed item (for reference)
	-- This is a workaround - ideally meshes should be in ReplicatedStorage
	-- For now, let's create a simple placeholder

	-- Create a simple box placeholder if no template found
	local placeholder = Instance.new("Part")
	placeholder.Size = Vector3.new(2, 2, 2)
	placeholder.Color = Color3.fromRGB(100, 100, 100)
	return placeholder
end

-- Calculate grid size from mesh bounds
function PlacementController:CalculateGridSize(meshOrModel)
	local boundingBox
	if meshOrModel:IsA("Model") then
		local cf, size = meshOrModel:GetBoundingBox()
		boundingBox = size
	else
		boundingBox = meshOrModel.Size
	end

	return {
		x = math.max(1, math.ceil(boundingBox.X / GRID_CELL_SIZE)),
		z = math.max(1, math.ceil(boundingBox.Z / GRID_CELL_SIZE))
	}
end

-- Destroy the preview
function PlacementController:DestroyPreview()
	if self.overlayBox then
		self.overlayBox:Destroy()
		self.overlayBox = nil
	end
	if self.previewModel then
		self.previewModel:Destroy()
		self.previewModel = nil
	end
	self.previewParts = {}
end

-- Start the update loop
function PlacementController:StartUpdateLoop()
	if self.updateConnection then
		return
	end

	self.updateConnection = RunService.RenderStepped:Connect(function(deltaTime)
		self:UpdatePreview(deltaTime)
	end)
end

-- Stop the update loop
function PlacementController:StopUpdateLoop()
	if self.updateConnection then
		self.updateConnection:Disconnect()
		self.updateConnection = nil
	end
end

-- Check if ray angle is too shallow (causes jittery movement)
function PlacementController:IsRayAngleValid(rayDirection)
	-- Calculate angle from horizontal (dot product with up vector)
	local upVector = Vector3.new(0, 1, 0)
	local dotProduct = math.abs(rayDirection.Unit:Dot(-upVector))
	local angleFromVertical = math.deg(math.acos(dotProduct))
	local angleFromHorizontal = 90 - angleFromVertical
	
	return angleFromHorizontal >= MIN_RAY_ANGLE
end

-- Update preview position and color every frame
function PlacementController:UpdatePreview(deltaTime)
	if not self.previewModel or not self.isPlacementMode then
		return
	end
	
	-- On mobile, only update target position when actively touching
	local isMobile = UserInputService.TouchEnabled
	local shouldUpdateTarget = not isMobile or self.isTouching or (self.targetPosition == nil)
	
	if shouldUpdateTarget then
		-- Raycast from mouse/touch to find ground position
		local mouseLocation = UserInputService:GetMouseLocation()
		local unitRay = self.camera:ViewportPointToRay(mouseLocation.X, mouseLocation.Y)
		
		-- Check if ray angle is valid (not too shallow)
		if self:IsRayAngleValid(unitRay.Direction) then
			local raycastResult = self:RaycastToGround()
			
			if raycastResult then
				local worldPos = raycastResult.Position
				local snappedPos = self:SnapToGrid(worldPos)
				
				-- Update target position
				self.targetPosition = snappedPos
				self.lastValidPosition = snappedPos
				
				-- Check if placement is valid
				self.isValidPlacement = self:IsValidPlacement(snappedPos)
			end
		end
		-- If angle is invalid, keep using last valid position (don't update target)
	end
	
	-- If we have no target yet, try to get one or hide preview
	if not self.targetPosition then
		self.isValidPlacement = false
		self:SetPreviewColor(INVALID_COLOR)
		return
	end
	
	-- Store accurate placement position (grid-snapped target, not lerped display)
	self.currentPlacementPos = self.targetPosition
	
	-- Smoothly lerp display position towards target
	if self.displayPosition then
		local lerpFactor = math.min(1, deltaTime * LERP_SPEED)
		self.displayPosition = self.displayPosition:Lerp(self.targetPosition, lerpFactor)
	else
		-- First frame - snap to target
		self.displayPosition = self.targetPosition
	end
	
	-- Update preview to display position
	self:SetPreviewPosition(self.displayPosition)
	
	-- Update preview color
	self:SetPreviewColor(self.isValidPlacement and VALID_COLOR or INVALID_COLOR)
end

-- Raycast from mouse/touch to ground
function PlacementController:RaycastToGround()
	local mouseLocation = UserInputService:GetMouseLocation()
	local unitRay = self.camera:ViewportPointToRay(mouseLocation.X, mouseLocation.Y)

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	
	-- Build filter list (include overlay box to prevent feedback loop)
	local filterList = {
		self.player.Character,
		self.previewModel,
	}
	if self.overlayBox then
		table.insert(filterList, self.overlayBox)
	end
	raycastParams.FilterDescendantsInstances = filterList

	local raycastResult = Workspace:Raycast(
		unitRay.Origin,
		unitRay.Direction * MAX_PLACEMENT_DISTANCE,
		raycastParams
	)

	return raycastResult
end

-- Snap position to grid
function PlacementController:SnapToGrid(worldPos)
	if not self.placementZone then
		-- Snap to global grid
		return Vector3.new(
			math.floor(worldPos.X / GRID_CELL_SIZE + 0.5) * GRID_CELL_SIZE,
			worldPos.Y,
			math.floor(worldPos.Z / GRID_CELL_SIZE + 0.5) * GRID_CELL_SIZE
		)
	end

	-- Snap relative to placement zone origin
	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size
	local zoneOrigin = Vector3.new(
		zonePos.X - zoneSize.X / 2,
		zonePos.Y + zoneSize.Y / 2,  -- Top of zone
		zonePos.Z - zoneSize.Z / 2
	)

	local relativeX = worldPos.X - zoneOrigin.X
	local relativeZ = worldPos.Z - zoneOrigin.Z

	local gridX = math.floor(relativeX / GRID_CELL_SIZE)
	local gridZ = math.floor(relativeZ / GRID_CELL_SIZE)

	-- Convert back to world position (center of cell)
	return Vector3.new(
		zoneOrigin.X + (gridX * GRID_CELL_SIZE) + (GRID_CELL_SIZE / 2),
		zoneOrigin.Y,
		zoneOrigin.Z + (gridZ * GRID_CELL_SIZE) + (GRID_CELL_SIZE / 2)
	)
end

-- Set preview position
function PlacementController:SetPreviewPosition(worldPos)
	if not self.previewModel then
		return
	end

	-- Get bounding box to calculate height offset
	local boundingSize
	if self.previewModel:IsA("Model") then
		local _, size = self.previewModel:GetBoundingBox()
		boundingSize = size
	else
		boundingSize = self.previewModel.Size
	end
	
	-- Offset Y so the bottom of the item sits on the placement surface
	local heightOffset = boundingSize.Y / 2
	local adjustedPos = Vector3.new(worldPos.X, worldPos.Y + heightOffset, worldPos.Z)

	local rotationCFrame = CFrame.Angles(0, math.rad(self.rotation), 0)
	local targetCFrame = CFrame.new(adjustedPos) * rotationCFrame

	if self.previewModel:IsA("Model") then
		self.previewModel:PivotTo(targetCFrame)
	else
		self.previewModel.CFrame = targetCFrame
	end
	
	-- Update overlay box position to match model bounding box
	if self.overlayBox then
		local boundingCFrame
		if self.previewModel:IsA("Model") then
			boundingCFrame, boundingSize = self.previewModel:GetBoundingBox()
		else
			boundingCFrame = self.previewModel.CFrame
			boundingSize = self.previewModel.Size
		end
		self.overlayBox.CFrame = boundingCFrame
		self.overlayBox.Size = boundingSize + Vector3.new(1, 1, 1)
	end
	
end

-- Set preview color (updates overlay box)
function PlacementController:SetPreviewColor(color)
	if self.overlayBox then
		self.overlayBox.Color = color
	end
end

-- Check if placement is valid
function PlacementController:IsValidPlacement(worldPos)
	-- Must be inside placement zone
	if not self:IsInsidePlacementZone(worldPos) then
		return false
	end

	-- Check if space is occupied by existing placed items
	if self:IsSpaceOccupied(worldPos) then
		return false
	end

	return true
end

-- Check if there are any placed items at the given position using spatial query
function PlacementController:IsSpaceOccupied(worldPos)
	if not self.placementZone then
		return true  -- Can't verify, assume occupied for safety
	end
	
	-- Get the player's base and PlacedItems folder
	local baseNumber = self.playerClient:GetBaseNumber()
	if not baseNumber then
		return true
	end
	
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		return true
	end
	
	local baseModel = basesFolder:FindFirstChild("Base" .. baseNumber)
	if not baseModel then
		return true
	end
	
	local placedItemsFolder = baseModel:FindFirstChild("PlacedItems")
	if not placedItemsFolder then
		return false  -- No placed items folder means nothing is placed yet
	end
	
	-- Calculate the bounding box dimensions based on grid size
	local sizeX = self.gridSize.x
	local sizeZ = self.gridSize.z
	
	-- Swap dimensions if rotated 90 or 270 degrees
	if self.rotation == 90 or self.rotation == 270 then
		sizeX, sizeZ = sizeZ, sizeX
	end
	
	-- Calculate world-space dimensions (slightly smaller to avoid edge detection issues)
	local boxSizeX = (sizeX * GRID_CELL_SIZE) - 0.2
	local boxSizeZ = (sizeZ * GRID_CELL_SIZE) - 0.2
	local boxSizeY = 10  -- Generous height to catch items of varying heights
	
	-- Create the bounding box CFrame (centered on the position, elevated to cover item height)
	local boxCFrame = CFrame.new(worldPos.X, worldPos.Y + boxSizeY / 2, worldPos.Z)
	local boxSize = Vector3.new(boxSizeX, boxSizeY, boxSizeZ)
	
	-- Create overlap params to only check PlacedItems folder
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Include
	overlapParams.FilterDescendantsInstances = {placedItemsFolder}
	
	-- Check for parts in the bounding box
	local partsInBox = Workspace:GetPartBoundsInBox(boxCFrame, boxSize, overlapParams)
	
	-- Filter out beam-related parts (DataBeamGlow cylinders used for particle effects)
	for _, part in ipairs(partsInBox) do
		if part.Name ~= "DataBeamGlow" then
			return true  -- Found a real placed item
		end
	end
	
	return false  -- Only found beam parts or nothing
end

-- Check if the ENTIRE item footprint is inside PlacementZone
function PlacementController:IsInsidePlacementZone(worldPos)
	if not self.placementZone then
		return false
	end

	local zonePos = self.placementZone.Position
	local zoneSize = self.placementZone.Size

	local minX = zonePos.X - zoneSize.X / 2
	local maxX = zonePos.X + zoneSize.X / 2
	local minZ = zonePos.Z - zoneSize.Z / 2
	local maxZ = zonePos.Z + zoneSize.Z / 2

	-- Calculate item half-extents based on grid size
	local sizeX = self.gridSize.x
	local sizeZ = self.gridSize.z
	
	-- Swap dimensions if rotated 90 or 270 degrees
	if self.rotation == 90 or self.rotation == 270 then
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

-- Rotate preview 90 degrees
function PlacementController:Rotate()
	self.rotation = (self.rotation + 90) % 360
	print("[PlacementController] Rotated to:", self.rotation, "degrees")
end

-- Attempt to place the item
function PlacementController:AttemptPlace()
	if not self.isValidPlacement then
		print("[PlacementController] Invalid placement position")
		
		-- Show error notification
		local nc = NotificationComponent.GetInstance()
		if nc then
			nc:ShowToast("Invalid placement location", "error")
		end
		return
	end

	if not self.currentPlacementPos then
		return
	end

	-- Send placement request to server
	RemoteService:FireServer(RemoteDefinitions.Events.PLACE_ITEM, {
		itemType = self.itemType,
		itemId = self.itemId,
		uuid = self.uuid,
		worldPos = {
			x = self.currentPlacementPos.X,
			y = self.currentPlacementPos.Y,
			z = self.currentPlacementPos.Z,
		},
		rotation = self.rotation,
	})

	print("[PlacementController] Sent placement request")
end

-- Handle placement result from server
function PlacementController:OnPlacementResult(result)
	local nc = NotificationComponent.GetInstance()
	
	if result.success then
		print("[PlacementController] Placement successful!")
		-- Tool will be destroyed by server, triggering OnToolUnequipped
		
		-- Show success notification with item name
		if nc and result.itemId then
			local itemData = getItemData(result.itemType, result.itemId)
			local itemName = itemData and itemData.name or result.itemId
			nc:ShowToast("Placed " .. itemName .. "!", "success")
		end
	else
		print("[PlacementController] Placement failed:", result.message)
		
		-- Show error notification
		if nc then
			nc:ShowToast(result.message or "Placement failed", "error")
		end
	end
end

-- Cleanup
function PlacementController:Cleanup()
	self:StopUpdateLoop()
	self:DestroyPreview()

	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	print("[PlacementController] Cleaned up")
end

return PlacementController
