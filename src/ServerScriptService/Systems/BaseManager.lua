-- ServerScriptService/Systems/BaseManager.lua
-- Manages base slot assignments for players
-- Singleton pattern - returns a single instance

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local BaseManager = {}
BaseManager.__index = BaseManager

-- Configuration
local MAX_BASES = 8

function BaseManager.new()
	local self = setmetatable({}, BaseManager)

	-- Track base assignments
	self.baseAssignments = {} -- [player] = baseNumber
	self.occupiedBases = {}   -- [baseNumber] = player

	-- Cache base spawn points
	self.baseSpawns = {}

	-- Initialize
	self:Initialize()

	return self
end

function BaseManager:Initialize()
	-- Find and cache base spawn points from Workspace.Bases
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		warn("[BaseManager] Bases folder not found in Workspace!")
		warn("[BaseManager] Create Workspace > Bases > Base1, Base2, etc.")
		return
	end

	-- Look for spawn points numbered 1-8
	for i = 1, MAX_BASES do
		local baseName = "Base" .. i
		local base = basesFolder:FindFirstChild(baseName)

		if base then
			-- Look for spawn point within the base
			local spawnPoint = base:FindFirstChild("SpawnPoint") or base:FindFirstChild("Spawn")

			if spawnPoint and spawnPoint:IsA("BasePart") then
				self.baseSpawns[i] = spawnPoint
			elseif base:IsA("Model") and base.PrimaryPart then
				-- Fallback: use the base model's primary part
				self.baseSpawns[i] = base.PrimaryPart
				print("[BaseManager] Using PrimaryPart as spawn for", baseName)
			else
				warn("[BaseManager] No spawn point found for", baseName)
			end
		else
			warn("[BaseManager] Base not found:", baseName)
		end
	end

	print("[BaseManager] Initialized with", self:CountSpawns(), "bases")
end

function BaseManager:CountSpawns()
	local count = 0
	for _ in pairs(self.baseSpawns) do
		count = count + 1
	end
	return count
end

-- Assign an available base to a player
function BaseManager:AssignBase(player)
	-- Check if player already has a base
	if self.baseAssignments[player] then
		return self.baseAssignments[player]
	end

	-- Find first available base
	for baseNumber = 1, MAX_BASES do
		if not self.occupiedBases[baseNumber] then
			-- Assign the base
			self.baseAssignments[player] = baseNumber
			self.occupiedBases[baseNumber] = player

			-- Fire event for other systems to react
			GameEvents.BaseAssigned:Fire(player, baseNumber)

			print("[BaseManager] Assigned base", baseNumber, "to", player.Name)
			return baseNumber
		end
		
	end

	-- No bases available
	warn("[BaseManager] No available bases for", player.Name)
	return nil
end

-- Free a player's base assignment
function BaseManager:FreeBase(player)
	local baseNumber = self.baseAssignments[player]

	if baseNumber then
		self.baseAssignments[player] = nil
		self.occupiedBases[baseNumber] = nil

		-- Fire event for other systems to react
		GameEvents.BaseReleased:Fire(player, baseNumber)

		print("[BaseManager] Freed base", baseNumber, "from", player.Name)
		return baseNumber
	end
	

	return nil
end

-- Get a player's assigned base number
function BaseManager:GetPlayerBase(player)
	return self.baseAssignments[player]
end

-- Get the player occupying a specific base
function BaseManager:GetBaseOccupant(baseNumber)
	return self.occupiedBases[baseNumber]
end

-- Get spawn position for a base (Vector3)
function BaseManager:GetBaseSpawnPosition(baseNumber)
	local spawnPart = self.baseSpawns[baseNumber]

	if spawnPart then
		-- Offset Y by 5 studs to avoid spawning inside part
		return spawnPart.Position + Vector3.new(0, 5, 0)
	end
		
	-- Fallback spawn position
	warn("[BaseManager] No spawn point for base", baseNumber)
	return Vector3.new(0, 10, 0)
end

-- Get spawn CFrame for a base (includes rotation)
function BaseManager:GetBaseSpawnCFrame(baseNumber)
	local spawnPart = self.baseSpawns[baseNumber]

	if spawnPart then
		-- Offset Y by 5 studs to avoid spawning inside part
		return spawnPart.CFrame + Vector3.new(0, 5, 0)
	end

	-- Fallback spawn CFrame
	return CFrame.new(0, 10, 0)
end

-- Check if a base is available
function BaseManager:IsBaseAvailable(baseNumber)
	return not self.occupiedBases[baseNumber]
end

-- Get the base model itself
function BaseManager:GetBaseModel(baseNumber)
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		return nil
	end
	return basesFolder:FindFirstChild("Base" .. baseNumber)
end

-- Get the PlacementZone part from a base
function BaseManager:GetPlacementZone(baseNumber)
	local baseModel = self:GetBaseModel(baseNumber)
	if baseModel then
		return baseModel:FindFirstChild("PlacementZone")
	end
	return nil
end


-- Get count of available bases
function BaseManager:GetAvailableBaseCount()
	local count = 0
	for i = 1, MAX_BASES do
		if not self.occupiedBases[i] then
			count = count + 1
		end
	end
	return count
end

-- Create singleton instance
local instance = BaseManager.new()

return instance