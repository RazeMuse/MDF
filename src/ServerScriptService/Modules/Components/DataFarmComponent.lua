-- ServerScriptService/Modules/Components/DataFarmComponent.lua
-- Handles data generation from bots, storage in cubes, and collection

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseComponent = require(script.Parent.BaseComponent)
local BaseManager = require(ServerScriptService.Systems.BaseManager)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)
local BotAnimator = require(ServerScriptService.Modules.BotAnimator)
local MoneyFormatter = require(ReplicatedStorage.Shared.MoneyFormatter)

-- UI templates
local uiFolder = ReplicatedStorage:WaitForChild("UI")
local botBillboardTemplate = uiFolder:WaitForChild("BotBillboardTemplate")
local cubeBillboardTemplate = uiFolder:WaitForChild("CubeBillboardTemplate")

-- Configuration
local TICK_INTERVAL = 1 -- seconds
local MAX_OFFLINE_SECONDS = 86400 -- 24 hours
local MIN_OFFLINE_SECONDS = 60 -- 1 minute
local COLLECTION_DEBOUNCE = 0.5 -- seconds
local BILLBOARD_GAP = 1.5 -- studs above the top of the object
local BEAM_TEXTURE_ID = "rbxassetid://105132094286104"

local DataFarmComponent = setmetatable({}, BaseComponent)
DataFarmComponent.__index = DataFarmComponent

function DataFarmComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, DataFarmComponent)

	self.componentName = "DataFarmComponent"

	-- State
	self.tickThread = nil
	self.beams = {} -- {botUUID = {beam, botAttachment, cubeAttachment, targetCubeUUID}}
	self.botTargets = {} -- {botUUID = cubeUUID}
	self.billboards = {} -- {uuid = billboardGui}
	self.cubeTouchConnections = {} -- {cubeUUID = connection}
	self.collectionDebounce = {} -- {cubeUUID = lastCollectTime}

	-- Performance caches
	self.instanceCache = {} -- {uuid = instance} - caches FindItemByUUID lookups
	self.cubeEntryCache = {} -- {uuid = cubeEntry} - caches GetCubeEntry lookups
	self.cubeEntryCacheValid = false -- flag to invalidate cube cache when profile changes

	-- Cached references
	self.baseModel = nil
	self.placedItemsFolder = nil
	self.dataSignpost = nil

	self:Initialize()

	return self
end

function DataFarmComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Get base references
	local baseNumber = self.playerServer:GetBaseNumber()
	self.baseModel = BaseManager:GetBaseModel(baseNumber)

	if self.baseModel then
		self.placedItemsFolder = self.baseModel:FindFirstChild("PlacedItems")
		self.dataSignpost = self.baseModel:FindFirstChild("DataSignpost")
	end

	-- Listen for profile loaded to calculate offline progress
	-- (This runs BEFORE PlacementComponent restores items, which is fine since
	-- offline progress only reads from profile data, not spawned instances)
	local profileConnection = GameEvents.ProfileLoaded.Event:Connect(function(player)
		if player == self.player then
			print("[DataFarmComponent] ProfileLoaded - calculating offline progress")
			task.defer(function()
				self:CalculateOfflineProgress()
			end)
		end
	end)
	self:AddConnection(profileConnection)
	
	-- Listen for items restored to setup billboards, beams, and start tick loop
	-- (This runs AFTER PlacementComponent has spawned all saved items)
	local itemsRestoredConnection = GameEvents.ItemsRestored.Event:Connect(function(player)
		if player == self.player then
			print("[DataFarmComponent] ItemsRestored - setting up visuals and tick loop")
			self:OnItemsRestored()
		end
	end)
	self:AddConnection(itemsRestoredConnection)

	-- Listen for new items being placed
	local itemPlacedConnection = GameEvents.ItemPlaced.Event:Connect(function(player, itemType, itemInstance, uuid)
		if player == self.player then
			self:OnItemPlaced(itemType, itemInstance, uuid)
		end
	end)
	self:AddConnection(itemPlacedConnection)

	print("[DataFarmComponent] Initialized for", self.player.Name)
end

-- Called when PlacementComponent has finished restoring all placed items
function DataFarmComponent:OnItemsRestored()
	print("[DataFarmComponent] OnItemsRestored called for", self.player.Name)

	-- Clear caches since items are being restored fresh
	self.instanceCache = {}
	self:InvalidateCubeCache()

	-- Refresh placedItemsFolder reference
	if self.baseModel then
		self.placedItemsFolder = self.baseModel:FindFirstChild("PlacedItems")
		print("[DataFarmComponent] PlacedItems folder:", self.placedItemsFolder)
	else
		print("[DataFarmComponent] baseModel is nil!")
	end

	if not self.placedItemsFolder then
		warn("[DataFarmComponent] PlacedItems folder not found, skipping setup")
		return
	end

	-- Setup billboards and touch detection for existing items
	self:SetupExistingItems()

	-- Initialize signpost display with current data
	self:UpdateSignpostDisplay()

	-- Start the tick loop
	self:StartTickLoop()

	print("[DataFarmComponent] Setup complete for", self.player.Name)
end

-- Setup billboards and touch for items that were restored from profile
function DataFarmComponent:SetupExistingItems()
	local profile = self:GetProfile()
	if not profile then return end

	-- Setup bots
	for _, botEntry in ipairs(profile.placedItems.bots or {}) do
		local botInstance = self:FindItemByUUID(botEntry.uuid)
		if botInstance then
			local botData = BotData.GetById(botEntry.itemId)
			if botData then
				self:CreateBotBillboard(botInstance, botData)
				BotAnimator:StartAnimating(botInstance, botData.id)
			end
		end
	end

	-- Setup cubes
	for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
		local cubeInstance = self:FindItemByUUID(cubeEntry.uuid)
		if cubeInstance then
			local cubeData = CubeData.GetById(cubeEntry.itemId)
			if cubeData then
				-- Ensure currentStorage exists
				if cubeEntry.currentStorage == nil then
					cubeEntry.currentStorage = 0
				end
				self:CreateCubeBillboard(cubeInstance, cubeData, cubeEntry.currentStorage)
				self:SetupCubeTouch(cubeInstance, cubeEntry.uuid)
			end
		end
	end
end

-- Called when a new item is placed
function DataFarmComponent:OnItemPlaced(itemType, itemInstance, uuid)
	-- Cache the new instance immediately
	self.instanceCache[uuid] = itemInstance

	local profile = self:GetProfile()
	if not profile then return end

	if itemType == "bot" then
		-- Find the bot entry in profile
		for _, botEntry in ipairs(profile.placedItems.bots or {}) do
			if botEntry.uuid == uuid then
				local botData = BotData.GetById(botEntry.itemId)
				if botData then
					self:CreateBotBillboard(itemInstance, botData)
					BotAnimator:StartAnimating(itemInstance, botData.id)
				end
				break
			end
		end
	elseif itemType == "cube" then
		-- Invalidate cube cache since a new cube was added
		self:InvalidateCubeCache()

		-- Find the cube entry in profile
		for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
			if cubeEntry.uuid == uuid then
				local cubeData = CubeData.GetById(cubeEntry.itemId)
				if cubeData then
					-- Initialize currentStorage if not set
					if cubeEntry.currentStorage == nil then
						cubeEntry.currentStorage = 0
					end
					self:CreateCubeBillboard(itemInstance, cubeData, cubeEntry.currentStorage)
					self:SetupCubeTouch(itemInstance, cubeEntry.uuid)
				end
				break
			end
		end
	end
end

-- Find a spawned item instance by UUID (with caching)
function DataFarmComponent:FindItemByUUID(uuid)
	if not self.placedItemsFolder then return nil end

	-- Check cache first
	local cached = self.instanceCache[uuid]
	if cached and cached.Parent then
		-- Cached instance still exists
		return cached
	end

	-- Cache miss or stale - search and cache result
	for _, item in ipairs(self.placedItemsFolder:GetChildren()) do
		if item:GetAttribute("UUID") == uuid then
			self.instanceCache[uuid] = item
			return item
		end
	end

	-- Not found - clear any stale cache entry
	self.instanceCache[uuid] = nil
	return nil
end

-- Start the tick loop for data generation
function DataFarmComponent:StartTickLoop()
	if self.tickThread then return end

	self.tickThread = task.spawn(function()
		while self:IsPlayerValid() do
			self:OnTick()
			task.wait(TICK_INTERVAL)
		end
	end)

	-- Store for cleanup
	self:AddConnection({
		Connected = true,
		Disconnect = function()
			if self.tickThread then
				task.cancel(self.tickThread)
				self.tickThread = nil
			end
		end
	})
end

-- Main tick function - generates data and updates visuals
function DataFarmComponent:OnTick()
	local profile = self:GetProfile()
	if not profile then return end

	local placedBots = profile.placedItems.bots or {}
	local placedCubes = profile.placedItems.cubes or {}

	-- Skip if no bots or cubes
	if #placedBots == 0 or #placedCubes == 0 then
		-- Remove all beams if no valid targets
		for botUUID, _ in pairs(self.beams) do
			self:RemoveBeam(botUUID)
		end
		self.botTargets = {}
		return
	end

	-- Process each bot
	for _, botEntry in ipairs(placedBots) do
		local botData = BotData.GetById(botEntry.itemId)
		if not botData then continue end

		local botInstance = self:FindItemByUUID(botEntry.uuid)
		if not botInstance then continue end

		local botPosition = self:GetInstancePosition(botInstance)
		if not botPosition then continue end

		-- Always find the nearest non-full cube (re-evaluate every tick)
		-- This ensures bots switch to closer cubes when they become available
		local nearestCube = self:FindNearestNonFullCube(botPosition, placedCubes)
		
		if not nearestCube then
			-- No valid cube available, remove beam and clear target
			self:RemoveBeam(botEntry.uuid)
			self.botTargets[botEntry.uuid] = nil
			BotAnimator:SetWorkingState(botInstance, false)
			continue
		end
		
		-- Update target
		self.botTargets[botEntry.uuid] = nearestCube.uuid

		-- Transfer data to target cube
		local targetUUID = self.botTargets[botEntry.uuid]
		if targetUUID then
			self:TransferData(botEntry.uuid, targetUUID, botData.collectRate)

			-- Update beam
			local cubeInstance = self:FindItemByUUID(targetUUID)
			if cubeInstance then
				self:UpdateBeam(botEntry.uuid, botInstance, cubeInstance, targetUUID)
				BotAnimator:SetWorkingState(botInstance, true)
			end
		end
	end

	-- Update all cube billboards
	for _, cubeEntry in ipairs(placedCubes) do
		self:UpdateCubeBillboard(cubeEntry.uuid)
	end

	-- Update signpost display
	self:UpdateSignpostDisplay()
end

-- Find nearest cube that has remaining capacity
function DataFarmComponent:FindNearestNonFullCube(botPosition, placedCubes)
	local nearestCube = nil
	local nearestDistance = math.huge

	for _, cubeEntry in ipairs(placedCubes) do
		local cubeData = CubeData.GetById(cubeEntry.itemId)
		if not cubeData then continue end

		local remaining = cubeData.capacity - (cubeEntry.currentStorage or 0)
		if remaining <= 0 then continue end

		local cubeInstance = self:FindItemByUUID(cubeEntry.uuid)
		if not cubeInstance then continue end

		local cubePosition = self:GetInstancePosition(cubeInstance)
		if not cubePosition then continue end

		local distance = (botPosition - cubePosition).Magnitude
		if distance < nearestDistance then
			nearestDistance = distance
			nearestCube = cubeEntry
		end
	end

	return nearestCube
end

-- Get position of an instance (Model or Part)
function DataFarmComponent:GetInstancePosition(instance)
	if instance:IsA("Model") then
		local primaryPart = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart")
		if primaryPart then
			return primaryPart.Position
		end
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	return nil
end

-- Get cube entry from profile by UUID (with caching)
function DataFarmComponent:GetCubeEntry(cubeUUID)
	local profile = self:GetProfile()
	if not profile then return nil end

	-- Rebuild cache if invalid
	if not self.cubeEntryCacheValid then
		self.cubeEntryCache = {}
		for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
			self.cubeEntryCache[cubeEntry.uuid] = cubeEntry
		end
		self.cubeEntryCacheValid = true
	end

	return self.cubeEntryCache[cubeUUID]
end

-- Invalidate cube entry cache (call when cubes are added/removed)
function DataFarmComponent:InvalidateCubeCache()
	self.cubeEntryCacheValid = false
end

-- Get the cube with the largest currentStorage (for raid targeting)
function DataFarmComponent:GetLargestCube()
	local profile = self:GetProfile()
	if not profile then return nil end
	
	-- Ensure placedItemsFolder exists
	if not self.placedItemsFolder then return nil end

	local largestCube = nil
	local largestStorage = 0
	local largestInstance = nil

	for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
		local storage = cubeEntry.currentStorage or 0
		if storage > largestStorage then
			-- Only consider this cube if its instance exists in workspace
			local cubeInstance = self:FindItemByUUID(cubeEntry.uuid)
			if cubeInstance then
				largestStorage = storage
				largestCube = cubeEntry
				largestInstance = cubeInstance
			end
		end
	end

	if largestCube and largestInstance then
		return {
			uuid = largestCube.uuid,
			currentStorage = largestCube.currentStorage or 0,
			instance = largestInstance,
			entry = largestCube
		}
	end

	return nil
end

-- Drain data from a cube (used by RaidManager for stealing)
-- Returns the actual amount drained (may be less than requested if cube doesn't have enough)
function DataFarmComponent:DrainCube(uuid, amount)
	local cubeEntry = self:GetCubeEntry(uuid)
	if not cubeEntry then return 0 end

	local currentStorage = cubeEntry.currentStorage or 0
	if currentStorage <= 0 then return 0 end

	-- Can't drain more than exists
	local actualDrain = math.min(amount, currentStorage)
	actualDrain = math.floor(actualDrain) -- Ensure whole number
	if actualDrain < 1 then actualDrain = math.min(1, currentStorage) end -- Minimum 1

	cubeEntry.currentStorage = currentStorage - actualDrain

	-- Update billboard to reflect new storage
	self:UpdateCubeBillboard(uuid)

	return actualDrain
end

-- Transfer data from bot to cube
function DataFarmComponent:TransferData(botUUID, cubeUUID, amount)
	local cubeEntry = self:GetCubeEntry(cubeUUID)
	if not cubeEntry then return end

	local cubeData = CubeData.GetById(cubeEntry.itemId)
	if not cubeData then return end

	local currentStorage = cubeEntry.currentStorage or 0
	local remaining = cubeData.capacity - currentStorage
	local toAdd = math.min(amount, remaining)

	cubeEntry.currentStorage = currentStorage + toAdd
end

-- ==================== SIGNPOST & AUTOCOLLECT ====================

-- Get total collectible data across all cubes
function DataFarmComponent:GetTotalCollectible()
	local profile = self:GetProfile()
	if not profile then return 0 end

	local total = 0
	for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
		total = total + (cubeEntry.currentStorage or 0)
	end

	return total
end

-- Update the signpost display with current collectible amount
function DataFarmComponent:UpdateSignpostDisplay()
	if not self.dataSignpost then return end

	local total = self:GetTotalCollectible()
	local formattedAmount = MoneyFormatter.FormatNoPrefix(total)

	-- Navigate to the DataAmount label
	local head = self.dataSignpost:FindFirstChild("Head")
	if not head then return end

	local surfaceGui = head:FindFirstChild("SurfaceGui")
	if not surfaceGui then return end

	local mainFrame = surfaceGui:FindFirstChild("MainFrame")
	if not mainFrame then return end

	local frame = mainFrame:FindFirstChild("Frame")
	if not frame then return end

	local dataAmountLabel = frame:FindFirstChild("DataAmount")
	if dataAmountLabel then
		dataAmountLabel.Text = formattedAmount
	end
end

-- Collect all cube data at once (used by autocollect)
-- silent: if true, skips CUBE_COLLECTED event (just money update)
function DataFarmComponent:CollectAllCubes(silent)
	local profile = self:GetProfile()
	if not profile then return 0 end

	local totalCollected = 0

	for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
		local storedData = cubeEntry.currentStorage or 0
		if storedData > 0 then
			totalCollected = totalCollected + storedData
			cubeEntry.currentStorage = 0

			-- Update billboard for this cube
			self:UpdateCubeBillboard(cubeEntry.uuid)
		end
	end

	if totalCollected > 0 then
		-- Add to player's money
		-- Add to player's money
		profile.money = profile.money + totalCollected

		-- Track data collected for leaderboards
		if profile.stats then
			profile.stats.totalDataCollected = (profile.stats.totalDataCollected or 0) + totalCollected
			profile.stats.dataCollectedToday = (profile.stats.dataCollectedToday or 0) + totalCollected
		end

		-- Update signpost
		self:UpdateSignpostDisplay()

		-- Send money update to client (triggers money UI animation)
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.MONEY_UPDATE, profile.money)

		-- Only send collection feedback if not silent
		if not silent then
			RemoteService:FireClient(self.player, RemoteDefinitions.Events.CUBE_COLLECTED, {
				amount = totalCollected,
				cubeUUID = "all", -- Indicates bulk collection
			})
		end

		-- Sync daily stats to client (for leaderboard signposts)
		if profile.stats then
			RemoteService:FireClient(self.player, RemoteDefinitions.Events.DAILY_STATS_INIT, {
				dataCollectedToday = profile.stats.dataCollectedToday or 0,
				playtimeToday = profile.stats.playtimeToday or 0,
				serverTime = workspace:GetServerTimeNow(),
			})
		end
	end

	return totalCollected
end

-- ==================== VISUAL METHODS ====================
-- ==================== VISUAL METHODS ====================

-- Create billboard for a bot
function DataFarmComponent:CreateBotBillboard(botInstance, botData)
	local uuid = botInstance:GetAttribute("UUID")
	if not uuid then return end

	-- Remove existing billboard if any
	if self.billboards[uuid] then
		self.billboards[uuid]:Destroy()
	end

	local billboard = botBillboardTemplate:Clone()
	billboard.Name = "BotBillboard"

	-- Set text
	local frame = billboard:FindFirstChild("Frame")
	if frame then


		local rateLabel = frame:FindFirstChild("RateLabel")
		if rateLabel then
			rateLabel.Text = MoneyFormatter.FormatCompact(botData.collectRate, "+") .. "/s"
		end
	end

	-- Attach to instance
	local adornee = botInstance:IsA("Model") and (botInstance.PrimaryPart or botInstance:FindFirstChildWhichIsA("BasePart")) or botInstance
	billboard.Adornee = adornee
	billboard.Parent = botInstance
	
	-- Position billboard above the object (dynamic based on size)
	billboard.StudsOffset = Vector3.new(0, adornee.Size.Y / 2 + BILLBOARD_GAP, 0)

	self.billboards[uuid] = billboard
end

-- Create billboard for a cube
function DataFarmComponent:CreateCubeBillboard(cubeInstance, cubeData, currentStorage)
	local uuid = cubeInstance:GetAttribute("UUID")
	if not uuid then return end

	-- Remove existing billboard if any
	if self.billboards[uuid] then
		self.billboards[uuid]:Destroy()
	end

	local billboard = cubeBillboardTemplate:Clone()
	billboard.Name = "CubeBillboard"

	-- Set initial text
	self:UpdateCubeBillboardDisplay(billboard, cubeData.capacity, currentStorage or 0)

	-- Attach to instance
	local adornee = cubeInstance:IsA("Model") and (cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")) or cubeInstance
	billboard.Adornee = adornee
	billboard.Parent = cubeInstance
	
	-- Position billboard above the object (dynamic based on size)
	billboard.StudsOffset = Vector3.new(0, adornee.Size.Y / 2 + BILLBOARD_GAP, 0)

	self.billboards[uuid] = billboard
end

-- Update cube billboard text and color
function DataFarmComponent:UpdateCubeBillboard(cubeUUID)
	local billboard = self.billboards[cubeUUID]
	if not billboard then return end

	local cubeEntry = self:GetCubeEntry(cubeUUID)
	if not cubeEntry then return end

	local cubeData = CubeData.GetById(cubeEntry.itemId)
	if not cubeData then return end

	self:UpdateCubeBillboardDisplay(billboard, cubeData.capacity, cubeEntry.currentStorage or 0)
end

-- Update the display of a cube billboard
function DataFarmComponent:UpdateCubeBillboardDisplay(billboard, capacity, currentStorage)
	local frame = billboard:FindFirstChild("Frame")
	if not frame then return end

	local storageLabel = frame:FindFirstChild("StorageLabel")
	if storageLabel then
		storageLabel.Text = MoneyFormatter.FormatCompact(currentStorage) .. " / " .. MoneyFormatter.FormatCompact(capacity)

		-- Change color when full
		if currentStorage >= capacity then
			storageLabel.TextColor3 = Color3.fromRGB(100, 255, 100) -- Green (full/ready to collect)
		else
			storageLabel.TextColor3 = Color3.fromRGB(255, 255, 255) -- White
		end
	end
end

-- Create or update beam between bot and cube
function DataFarmComponent:UpdateBeam(botUUID, botInstance, cubeInstance, targetCubeUUID)
	local existingBeam = self.beams[botUUID]

	-- If beam exists and target is the same, just return
	if existingBeam and existingBeam.targetCubeUUID == targetCubeUUID then
		return
	end

	-- Remove old beam if target changed
	if existingBeam then
		self:RemoveBeam(botUUID)
	end

	-- Create new beam
	self:CreateBeam(botUUID, botInstance, cubeInstance, targetCubeUUID)
end

-- Create a beam between bot and cube
function DataFarmComponent:CreateBeam(botUUID, botInstance, cubeInstance, targetCubeUUID)
	-- Get the parts to attach to
	local botPart = botInstance:IsA("Model") and (botInstance.PrimaryPart or botInstance:FindFirstChildWhichIsA("BasePart")) or botInstance
	local cubePart = cubeInstance:IsA("Model") and (cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")) or cubeInstance

	if not botPart or not cubePart then return end

	-- Create attachments
	local botAttachment = Instance.new("Attachment")
	botAttachment.Name = "DataBeamAttachment"
	botAttachment.Parent = botPart

	local cubeAttachment = Instance.new("Attachment")
	cubeAttachment.Name = "DataBeamAttachment"
	cubeAttachment.Parent = cubePart

	-- Create beam
	local beam = Instance.new("Beam")
	beam.Name = "DataBeam"
	beam.Attachment0 = botAttachment
	beam.Attachment1 = cubeAttachment

	-- Visual properties
	beam.Color = ColorSequence.new(Color3.fromRGB(0, 143, 241))
	beam.Transparency = NumberSequence.new(0.3)
	beam.Width0 = 0.5
	beam.Width1 = 0.5
	beam.FaceCamera = true
	beam.TextureMode = Enum.TextureMode.Static
	beam.TextureSpeed = 0.5
	beam.TextureLength = 2
	beam.Texture = BEAM_TEXTURE_ID
	beam.Parent = botPart

	-- ========== LAYERED EFFECT (electricity particles along beam) ==========
	local particles = {}
	local glowCylinder = nil
	
	-- Create thin cylinder between bot and cube for particle emission
	local botPos = botPart.Position
	local cubePos = cubePart.Position
	local distance = (cubePos - botPos).Magnitude
	local midpoint = (botPos + cubePos) / 2
	
	glowCylinder = Instance.new("Part")
	glowCylinder.Name = "DataBeamGlow"
	glowCylinder.Shape = Enum.PartType.Cylinder
	glowCylinder.Material = Enum.Material.Neon
	glowCylinder.Color = Color3.fromRGB(0, 143, 241)
	glowCylinder.Size = Vector3.new(distance, 0.15, 0.15) -- thin cylinder
	glowCylinder.CFrame = CFrame.new(midpoint, cubePos) * CFrame.Angles(0, math.rad(90), 0)
	glowCylinder.Transparency = 1
	glowCylinder.CanCollide = false
	glowCylinder.Anchored = true
	glowCylinder.CastShadow = false
	glowCylinder.Parent = botPart.Parent
	
	-- Get electricity particle template
	local lightningFolder = ServerStorage:FindFirstChild("Particle effects")
	if lightningFolder then
		lightningFolder = lightningFolder:FindFirstChild("Lightning")
	end
	
	local electricityPart = lightningFolder and lightningFolder:FindFirstChild("A - ELECTRICITY 01")
	
	if electricityPart then
		local template = electricityPart:FindFirstChild("ELECTRIC")
		if template then
			local particle = template:Clone()
			
			-- Scale size down for beam effect
			local originalSize = template.Size
			local newKeypoints = {}
			for _, keypoint in ipairs(originalSize.Keypoints) do
				table.insert(newKeypoints, NumberSequenceKeypoint.new(
					keypoint.Time,
					keypoint.Value * 0.4, -- 40% scale
					keypoint.Envelope * 0.4
				))
			end
			particle.Size = NumberSequence.new(newKeypoints)
			
			-- Scale rate based on beam length for consistent density
			local ratePerStud = 10
			particle.Rate = math.clamp(ratePerStud * distance, 50, 200)
			
			-- Near-zero speed so particles hover in place along beam
			particle.Speed = NumberRange.new(0.1, 0.3)
			
			-- Parent to cylinder so particles emit along beam length
			particle.Parent = glowCylinder
			table.insert(particles, particle)
		end
	end
	-- ========== END LAYERED EFFECT ==========

	-- Store beam data
	self.beams[botUUID] = {
		beam = beam,
		botAttachment = botAttachment,
		cubeAttachment = cubeAttachment,
		targetCubeUUID = targetCubeUUID,
		glowCylinder = glowCylinder,
		particles = particles
	}
end

-- Remove a beam
function DataFarmComponent:RemoveBeam(botUUID)
	local beamData = self.beams[botUUID]
	if not beamData then return end

	if beamData.beam then beamData.beam:Destroy() end
	if beamData.botAttachment then beamData.botAttachment:Destroy() end
	if beamData.cubeAttachment then beamData.cubeAttachment:Destroy() end
	-- Layered effect cleanup (cylinder + particles)
	if beamData.glowCylinder then beamData.glowCylinder:Destroy() end
	if beamData.particles then
		for _, particle in ipairs(beamData.particles) do
			particle:Destroy()
		end
	end

	self.beams[botUUID] = nil
end

-- ==================== TOUCH COLLECTION ====================

-- Setup touch detection on a cube
function DataFarmComponent:SetupCubeTouch(cubeInstance, cubeUUID)
	local mainPart = cubeInstance:IsA("Model") and (cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")) or cubeInstance

	if not mainPart then return end

	-- Make sure player can walk through
	mainPart.CanCollide = false

	local connection = mainPart.Touched:Connect(function(hit)
		local character = hit.Parent
		local player = Players:GetPlayerFromCharacter(character)

		if player and player == self.player then
			self:CollectCube(cubeUUID)
		end
	end)

	self.cubeTouchConnections[cubeUUID] = connection
	self:AddConnection(connection)
end

-- Collect data from a cube
function DataFarmComponent:CollectCube(cubeUUID)
	-- Debounce
	local now = tick()
	local lastCollect = self.collectionDebounce[cubeUUID] or 0
	if now - lastCollect < COLLECTION_DEBOUNCE then
		return
	end
	self.collectionDebounce[cubeUUID] = now

	local profile = self:GetProfile()
	if not profile then return end

	-- Find the cube entry
	local cubeEntry = self:GetCubeEntry(cubeUUID)
	if not cubeEntry then return end

	local storedData = cubeEntry.currentStorage or 0
	if storedData <= 0 then return end

	-- Calculate friends bonus
	local friendCount = profile.invitedFriends and #profile.invitedFriends or 0
	local bonusMultiplier = 1 + (friendCount * 0.05)  -- 5% per friend
	local finalAmount = math.floor(storedData * bonusMultiplier)
	local bonusAmount = finalAmount - storedData

	-- Add to player's money (with bonus applied)
	-- Add to player's money (with bonus applied)
	profile.money = profile.money + finalAmount

	-- Track data collected for leaderboards
	if profile.stats then
		profile.stats.totalDataCollected = (profile.stats.totalDataCollected or 0) + finalAmount
		profile.stats.dataCollectedToday = (profile.stats.dataCollectedToday or 0) + finalAmount
	end

	-- Reset cube storage
	cubeEntry.currentStorage = 0

	-- Update billboard
	self:UpdateCubeBillboard(cubeUUID)

	-- Get cube position for client effects
	local cubeInstance = self:FindItemByUUID(cubeUUID)
	local cubePosition = nil
	local cubeSize = nil
	if cubeInstance then
		local cubePart = cubeInstance:IsA("Model") 
			and (cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")) 
			or cubeInstance
		if cubePart then
			cubePosition = cubePart.Position
			cubeSize = cubePart.Size
		end
	end

	-- Send feedback to client (includes bonus info and position for effects)
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.CUBE_COLLECTED, {
		amount = finalAmount,
		baseAmount = storedData,
		bonusAmount = bonusAmount,
		cubeUUID = cubeUUID,
		cubePosition = cubePosition,
		cubeSize = cubeSize,
	})

	-- Update money display
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.MONEY_UPDATE, profile.money)

	-- Sync daily stats to client (for leaderboard signposts)
	if profile.stats then
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.DAILY_STATS_INIT, {
			dataCollectedToday = profile.stats.dataCollectedToday or 0,
			playtimeToday = profile.stats.playtimeToday or 0,
			serverTime = workspace:GetServerTimeNow(),
		})
	end

	print("[DataFarmComponent] Player collected", storedData, "data from cube")
end

-- ==================== OFFLINE PROGRESS ====================

-- Calculate and apply offline progress
-- Calculate and apply offline progress
function DataFarmComponent:CalculateOfflineProgress()
	print("[DataFarmComponent] CalculateOfflineProgress called for", self.player.Name)
	
	local profile = self:GetProfile()
	if not profile then
		print("[DataFarmComponent] No profile found, skipping offline progress")
		return
	end

	local lastSave = profile.timestamps.lastSave
	print("[DataFarmComponent] lastSave timestamp:", lastSave)
	
	-- Update lastSave immediately after reading it to prevent race conditions
	-- This ensures the next offline calculation uses the correct baseline
	profile.timestamps.lastSave = os.time()
	
	if lastSave == 0 then
		print("[DataFarmComponent] First time player (lastSave=0), skipping offline progress")
		return -- First time player
	end

	local currentTime = os.time()
	local offlineSeconds = currentTime - lastSave
	print("[DataFarmComponent] Offline seconds (raw):", offlineSeconds)

	-- Cap offline time
	offlineSeconds = math.min(offlineSeconds, MAX_OFFLINE_SECONDS)

	if offlineSeconds < MIN_OFFLINE_SECONDS then
		print("[DataFarmComponent] Offline time too short:", offlineSeconds, "< MIN:", MIN_OFFLINE_SECONDS)
		return -- Too short, ignore
	end

	-- Calculate total generation rate from all bots
	local totalGenerationRate = 0
	local botCount = 0
	for _, botEntry in ipairs(profile.placedItems.bots or {}) do
		local botData = BotData.GetById(botEntry.itemId)
		if botData then
			totalGenerationRate = totalGenerationRate + botData.collectRate
			botCount = botCount + 1
		end
	end
	print("[DataFarmComponent] Bots:", botCount, "Total generation rate:", totalGenerationRate)

	if totalGenerationRate == 0 then
		print("[DataFarmComponent] No bots generating data, skipping offline progress")
		return -- No bots placed
	end

	-- Calculate total remaining capacity
	local totalRemainingCapacity = 0
	local cubeCount = 0
	for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
		local cubeData = CubeData.GetById(cubeEntry.itemId)
		if cubeData then
			local current = cubeEntry.currentStorage or 0
			totalRemainingCapacity = totalRemainingCapacity + (cubeData.capacity - current)
			cubeCount = cubeCount + 1
		end
	end
	print("[DataFarmComponent] Cubes:", cubeCount, "Total remaining capacity:", totalRemainingCapacity)

	-- Calculate potential data generated (what bots WOULD have produced)
	local potentialData = totalGenerationRate * offlineSeconds
	
	-- Calculate actual data stored (capped by capacity)
	local actualData = math.min(potentialData, totalRemainingCapacity)
	print("[DataFarmComponent] Potential data:", potentialData, "Actual data (capped):", actualData)

	-- Distribute data across cubes (fill in order) - only if there's capacity
	if actualData > 0 then
		local remainingData = actualData
		for _, cubeEntry in ipairs(profile.placedItems.cubes or {}) do
			if remainingData <= 0 then break end

			local cubeData = CubeData.GetById(cubeEntry.itemId)
			if cubeData then
				local current = cubeEntry.currentStorage or 0
				local space = cubeData.capacity - current
				local toAdd = math.min(space, remainingData)

				cubeEntry.currentStorage = current + toAdd
				remainingData = remainingData - toAdd
			end
		end
		
	
	end

	-- Notify client with potential data (show what was generated, even if cubes were full)
	-- This gives feedback even when storage is at capacity
	if potentialData > 0 then
		print("[DataFarmComponent] Firing OFFLINE_PROGRESS event with data:", potentialData)
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.OFFLINE_PROGRESS, {
			dataGenerated = potentialData,  -- Show potential, not actual (for user feedback)
			dataStored = actualData,        -- Include actual stored amount if needed
			offlineTime = offlineSeconds,
			cubesFull = (totalRemainingCapacity == 0),
		})

		print("[DataFarmComponent] Offline progress:", potentialData, "data generated,", actualData, "stored over", offlineSeconds, "seconds")
	end
end

-- ==================== CLEANUP ====================

function DataFarmComponent:Cleanup()
	-- Remove all beams
	for botUUID, _ in pairs(self.beams) do
		self:RemoveBeam(botUUID)
	end

	-- Remove all billboards
	for uuid, billboard in pairs(self.billboards) do
		if billboard then
			billboard:Destroy()
		end
	end

	-- Stop all bot animations
	local profile = self:GetProfile()
	if profile then
		for _, botEntry in ipairs(profile.placedItems.bots or {}) do
			local botInstance = self:FindItemByUUID(botEntry.uuid)
			if botInstance then
				BotAnimator:StopAnimating(botInstance)
			end
		end
	end
	-- Clear state
	self.beams = {}
	self.billboards = {}
	self.botTargets = {}
	self.cubeTouchConnections = {}
	self.collectionDebounce = {}
	self.tickThread = nil
	self.placedItemsFolder = nil
	self.baseModel = nil
	self.dataSignpost = nil

	BaseComponent.Cleanup(self)
end

return DataFarmComponent
