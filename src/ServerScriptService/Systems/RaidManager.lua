-- ServerScriptService/Systems/RaidManager.lua
-- Manages all active steal/sap connections between raiders and defenders
-- Singleton pattern - returns a single instance

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseManager = require(ServerScriptService.Systems.BaseManager)
local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

-- Configuration
local TICK_INTERVAL = 0.5        -- seconds between sap ticks
local SAP_RATE_PER_SECOND = 0.025 -- 2.5% per second
local MIN_SAP_AMOUNT = 1         -- minimum data per tick
local FLING_COOLDOWN = 5         -- seconds before attacker can raid again after being flung
local RAID_TIMEOUT = 60          -- seconds before raid automatically ends

-- Beam visual settings
local BEAM_COLOR = Color3.fromRGB(255, 50, 50) -- Red
local BEAM_TRANSPARENCY = 0.3
local BEAM_WIDTH = 0.6

local RaidManager = {}
RaidManager.__index = RaidManager

function RaidManager.new()
	local self = setmetatable({}, RaidManager)

	-- Active sap connections: [attackerPlayer] = connectionData
	self.activeConnections = {}
	
	-- Fling cooldowns: [player] = timestamp when they can raid again
	self.flingCooldowns = {}
	
	-- Processing lock: [player] = true while processing a STEAL_START request
	self.processingRequest = {}
	
	-- Tick loop thread
	self.tickThread = nil

	self:Initialize()

	return self
end

function RaidManager:Initialize()
	-- Listen for steal requests from clients
	RemoteService:Connect(RemoteDefinitions.Events.STEAL_START, function(attacker)
		self:OnStealStartRequest(attacker)
	end)

	RemoteService:Connect(RemoteDefinitions.Events.STEAL_STOP, function(attacker)
		self:StopConnection(attacker, "unequipped")
	end)

	-- Listen for player flung (bat hit)
	GameEvents.PlayerFlung.Event:Connect(function(player)
		-- Always set cooldown when flung (even if not currently raiding)
		local cooldownExpiry = tick() + FLING_COOLDOWN
		self.flingCooldowns[player] = cooldownExpiry
		
		-- Set attribute so client can check immediately (before hold starts)
		player:SetAttribute("FlingCooldownExpiry", cooldownExpiry)
		
		-- Clear the attribute after cooldown expires
		task.delay(FLING_COOLDOWN, function()
			if player:GetAttribute("FlingCooldownExpiry") == cooldownExpiry then
				player:SetAttribute("FlingCooldownExpiry", nil)
			end
		end)
		
		if self:IsPlayerRaiding(player) then
			self:StopConnection(player, "flung")
		end
	end)

	-- Listen for players leaving
	Players.PlayerRemoving:Connect(function(player)
		self:OnPlayerRemoving(player)
	end)

	-- Start the tick loop
	self:StartTickLoop()

	print("[RaidManager] Initialized")
end


-- ==================== TICK LOOP ====================

function RaidManager:StartTickLoop()
	if self.tickThread then return end

	self.tickThread = task.spawn(function()
		while true do
			self:OnTick()
			task.wait(TICK_INTERVAL)
		end
	end)
end

function RaidManager:OnTick()
	-- Early exit if no active connections
	if not next(self.activeConnections) then
		return
	end

	-- Copy keys to avoid modifying table during iteration
	local attackers = {}
	for attacker in pairs(self.activeConnections) do
		table.insert(attackers, attacker)
	end

	-- Process each connection safely
	for _, attacker in ipairs(attackers) do
		local connection = self.activeConnections[attacker]
		if connection then
			self:ProcessConnection(attacker, connection)
		end
	end
end

function RaidManager:ProcessConnection(attacker, connection)
	-- Get defender's DataFarmComponent
	local defenderServer = PlayerServerManager.GetPlayerServer(connection.defender)
	if not defenderServer then
		self:StopConnection(attacker, "defender_left")
		return
	end

	local dataFarmComp = defenderServer:GetComponent("DataFarm")
	if not dataFarmComp then
		self:StopConnection(attacker, "error")
		return
	end

	-- Check if current target cube still has data
	local cubeEntry = dataFarmComp:GetCubeEntry(connection.targetCubeUUID)
	
	if not cubeEntry or (cubeEntry.currentStorage or 0) <= 0 then
		-- Current cube is empty, try to find next largest
		local nextCube = dataFarmComp:GetLargestCube()
		
		if nextCube and nextCube.currentStorage > 0 then
			-- Switch to new cube
			connection.targetCubeUUID = nextCube.uuid
			self:UpdateBeamTarget(attacker, connection, nextCube.instance)
			cubeEntry = nextCube.entry
		else
			-- All cubes empty, raid complete
			self:StopConnection(attacker, "complete")
			return
		end
	end

	-- Calculate sap amount
	local currentStorage = cubeEntry.currentStorage or 0
	local sapAmount = currentStorage * SAP_RATE_PER_SECOND * TICK_INTERVAL
	sapAmount = math.floor(sapAmount)
	sapAmount = math.max(sapAmount, MIN_SAP_AMOUNT)
	sapAmount = math.min(sapAmount, currentStorage)

	-- Drain the cube
	local actualDrained = dataFarmComp:DrainCube(connection.targetCubeUUID, sapAmount)
	
	if actualDrained > 0 then
		connection.totalStolen = connection.totalStolen + actualDrained

		-- Send update to attacker
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_UPDATE, {
			stolen = connection.totalStolen,
			thisTick = actualDrained
		})

		-- Send update to defender
		if connection.defender then
			RemoteService:FireClient(connection.defender, RemoteDefinitions.Events.STEAL_UPDATE, {
				totalLost = connection.totalStolen,
				thisTick = actualDrained,
				attackerName = attacker.Name,
				isDefender = true
			})
		end
	end
end

-- ==================== CONNECTION MANAGEMENT ====================

function RaidManager:OnStealStartRequest(attacker)
	print("[RaidManager DEBUG] OnStealStartRequest called for:", attacker.Name)
	
	-- Check processing lock (prevent race conditions)
	if self.processingRequest[attacker] then
		warn("[RaidManager] Already processing request for:", attacker.Name)
		return
	end
	
	-- Validate: player not already raiding
	if self.activeConnections[attacker] then
		warn("[RaidManager] Player already has active connection:", attacker.Name)
		return
	end
	
	-- Check fling cooldown
	local cooldownExpiry = self.flingCooldowns[attacker]
	if cooldownExpiry and tick() < cooldownExpiry then
		local remaining = math.ceil(cooldownExpiry - tick())
		warn("[RaidManager] Player still in fling cooldown:", attacker.Name, "remaining:", remaining)
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "fling_cooldown",
			cooldownRemaining = remaining
		})
		return
	end
	
	-- Set processing lock
	self.processingRequest[attacker] = true

	-- Get which base the attacker is in
	print("[RaidManager DEBUG] Checking which base attacker is in...")
	local baseNumber = self:GetBasePlayerIsIn(attacker)
	print("[RaidManager DEBUG] baseNumber:", baseNumber)
	if not baseNumber then
		warn("[RaidManager] Attacker not in any base")
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "not_in_base"
		})
		self.processingRequest[attacker] = nil
		return
	end

	-- Validate: not their own base (with type safety)
	local attackerBaseNumber = BaseManager:GetPlayerBase(attacker)
	print("[RaidManager DEBUG] attackerBaseNumber:", attackerBaseNumber)
	if attackerBaseNumber and tonumber(baseNumber) == tonumber(attackerBaseNumber) then
		warn("[RaidManager] Attacker tried to raid own base")
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "own_base"
		})
		self.processingRequest[attacker] = nil
		return
	end

	-- Get the defender (owner of the base)
	print("[RaidManager DEBUG] Getting defender for base:", baseNumber)
	local defender = BaseManager:GetBaseOccupant(baseNumber)
	print("[RaidManager DEBUG] defender:", defender)
	if not defender then
		warn("[RaidManager] No defender found for base", baseNumber)
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "no_defender"
		})
		self.processingRequest[attacker] = nil
		return
	end

	-- Get defender's DataFarmComponent
	print("[RaidManager DEBUG] Getting defender's PlayerServer...")
	local defenderServer = PlayerServerManager.GetPlayerServer(defender)
	print("[RaidManager DEBUG] defenderServer:", defenderServer)
	if not defenderServer then
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "defender_error"
		})
		self.processingRequest[attacker] = nil
		return
	end

	print("[RaidManager DEBUG] Getting DataFarmComponent...")
	local dataFarmComp = defenderServer:GetComponent("DataFarm")
	print("[RaidManager DEBUG] dataFarmComp:", dataFarmComp)
	if not dataFarmComp then
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "defender_error"
		})
		self.processingRequest[attacker] = nil
		return
	end

	-- Find largest cube to target
	print("[RaidManager DEBUG] Getting largest cube...")
	local targetCube = dataFarmComp:GetLargestCube()
	print("[RaidManager DEBUG] targetCube:", targetCube)
	if not targetCube or targetCube.currentStorage <= 0 then
		print("[RaidManager DEBUG] No data to steal - targetCube:", targetCube, "storage:", targetCube and targetCube.currentStorage)
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "no_data"
		})
		self.processingRequest[attacker] = nil
		return
	end

	-- Start the connection (this will clear the processing lock)
	print("[RaidManager DEBUG] Starting connection...")
	self:StartConnection(attacker, defender, baseNumber, targetCube)
end

function RaidManager:StartConnection(attacker, defender, defenderBaseNumber, targetCube)
	-- Clear processing lock (we're now committing to this connection attempt)
	self.processingRequest[attacker] = nil
	
	-- Create beam visual
	local beamData = self:CreateBeam(attacker, targetCube.instance)
	
	if not beamData then
		RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "beam_error"
		})
		return
	end

	-- Listen for attacker respawn/death to end connection
	local characterConnection
	characterConnection = attacker.CharacterRemoving:Connect(function()
		characterConnection:Disconnect()
		self:StopConnection(attacker, "respawned")
	end)

	-- Store connection
	self.activeConnections[attacker] = {
		defender = defender,
		defenderBaseNumber = defenderBaseNumber,
		targetCubeUUID = targetCube.uuid,
		totalStolen = 0,
		beam = beamData.beam,
		attachments = beamData.attachments,
		characterConnection = characterConnection,
		timeoutThread = nil, -- Will be set below
	}
	
	-- Start raid timeout (auto-end after RAID_TIMEOUT seconds)
	local timeoutThread = task.delay(RAID_TIMEOUT, function()
		print("[RaidManager DEBUG] Timeout fired for:", attacker.Name)
		if self.activeConnections[attacker] then
			print("[RaidManager DEBUG] Connection exists, calling StopConnection with reason 'timeout'")
			self:StopConnection(attacker, "timeout")
		else
			print("[RaidManager DEBUG] Connection already ended, skipping")
		end
	end)
	self.activeConnections[attacker].timeoutThread = timeoutThread
	
	-- Set IsRaiding attribute for teleport blocking
	attacker:SetAttribute("IsRaiding", true)

	-- Notify attacker of successful connection
	RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_MADE, {
		defenderName = defender.Name,
		cubeUUID = targetCube.uuid
	})

	-- Alert defender of intruder
	RemoteService:FireClient(defender, RemoteDefinitions.Events.RAID_ALERT, {
		attackerName = attacker.Name,
		attackerUserId = attacker.UserId
	})

	print("[RaidManager] Connection started:", attacker.Name, "->", defender.Name)
end

function RaidManager:StopConnection(attacker, reason)
	local connection = self.activeConnections[attacker]
	if not connection then return end

	-- Cleanup beam
	self:DestroyBeam(connection)

	-- Cleanup character connection listener
	if connection.characterConnection then
		connection.characterConnection:Disconnect()
	end
	
	-- Cancel timeout thread (skip if we're being called FROM the timeout)
	if connection.timeoutThread and reason ~= "timeout" then
		task.cancel(connection.timeoutThread)
	end
	
	-- Clear IsRaiding attribute
	attacker:SetAttribute("IsRaiding", nil)

	-- Convert stolen data to attacker's money (1:1)
	if connection.totalStolen > 0 then
		local attackerServer = PlayerServerManager.GetPlayerServer(attacker)
		if attackerServer then
			local profileComp = attackerServer:GetComponent("Profile")
			if profileComp then
				local profile = profileComp:GetProfileDataRef()
				if profile then
					profile.money = profile.money + connection.totalStolen

					-- Track data stolen for leaderboards
					if profile.stats then
						profile.stats.totalDataStolen = (profile.stats.totalDataStolen or 0) + connection.totalStolen
					end

					-- Trigger immediate leaderboard update (queued)
					local LeaderboardManager = require(ServerScriptService.Systems.LeaderboardManager)
					LeaderboardManager.OnDataStolen(attacker, profile)

					-- Sync money to client
					RemoteService:FireClient(attacker, RemoteDefinitions.Events.MONEY_UPDATE, profile.money)
				end
			end
		end
	end

	-- Notify attacker
	print("[RaidManager DEBUG] Sending STEAL_CONNECTION_BROKEN to:", attacker.Name, "reason:", reason, "totalStolen:", connection.totalStolen)
	RemoteService:FireClient(attacker, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
		reason = reason,
		totalStolen = connection.totalStolen
	})
	print("[RaidManager DEBUG] STEAL_CONNECTION_BROKEN sent successfully")

	-- Notify defender of data loss
	if connection.totalStolen > 0 and connection.defender then
		RemoteService:FireClient(connection.defender, RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, {
			reason = "raid_ended",
			totalLost = connection.totalStolen,
			attackerName = attacker.Name,
			isDefender = true
		})
	end

	-- Remove connection
	self.activeConnections[attacker] = nil

	print("[RaidManager] Connection ended:", attacker.Name, "reason:", reason, "stolen:", connection.totalStolen)
end

-- ==================== BEAM VISUALS ====================

function RaidManager:CreateBeam(attacker, cubeInstance)
	local character = attacker.Character
	if not character then return nil end

	local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoidRootPart then return nil end

	-- Get cube part
	local cubePart = cubeInstance
	if cubeInstance:IsA("Model") then
		cubePart = cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")
	end
	if not cubePart then return nil end

	-- Create attachments
	local attackerAttachment = Instance.new("Attachment")
	attackerAttachment.Name = "StealBeamAttachment"
	attackerAttachment.Parent = humanoidRootPart

	local cubeAttachment = Instance.new("Attachment")
	cubeAttachment.Name = "StealBeamAttachment"
	cubeAttachment.Parent = cubePart

	-- Create beam
	local beam = Instance.new("Beam")
	beam.Name = "StealBeam"
	beam.Attachment0 = cubeAttachment
	beam.Attachment1 = attackerAttachment
	beam.Color = ColorSequence.new(BEAM_COLOR)
	beam.Transparency = NumberSequence.new(BEAM_TRANSPARENCY)
	beam.Width0 = BEAM_WIDTH
	beam.Width1 = BEAM_WIDTH
	beam.FaceCamera = true
	beam.TextureMode = Enum.TextureMode.Static
	beam.TextureSpeed = 0.5
	beam.TextureLength = 2
	beam.Texture = "rbxassetid://105132094286104"
	beam.Parent = humanoidRootPart

	return {
		beam = beam,
		attachments = { attackerAttachment, cubeAttachment }
	}
end

function RaidManager:UpdateBeamTarget(attacker, connection, newCubeInstance)
	-- Get cube part
	local cubePart = newCubeInstance
	if newCubeInstance:IsA("Model") then
		cubePart = newCubeInstance.PrimaryPart or newCubeInstance:FindFirstChildWhichIsA("BasePart")
	end
	if not cubePart then return end

	-- Move the cube attachment to the new cube
	local cubeAttachment = connection.attachments[2]
	if cubeAttachment then
		cubeAttachment.Parent = cubePart
	end
end

function RaidManager:DestroyBeam(connection)
	if connection.beam then
		connection.beam:Destroy()
	end

	if connection.attachments then
		for _, attachment in ipairs(connection.attachments) do
			if attachment then
				attachment:Destroy()
			end
		end
	end
end

-- ==================== HELPER METHODS ====================

function RaidManager:GetBasePlayerIsIn(player)
	local character = player.Character
	if not character then return nil end

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not rootPart then return nil end

	-- Check each base's PlacementZone
	for baseNumber = 1, 8 do
		local zone = BaseManager:GetPlacementZone(baseNumber)
		if zone then
			-- Check if player is inside the zone bounds
			local cf = zone.CFrame
			local size = zone.Size
			local localPos = cf:PointToObjectSpace(rootPart.Position)
			
			if math.abs(localPos.X) <= size.X / 2
				and math.abs(localPos.Z) <= size.Z / 2 then
				return baseNumber
			end
		end
	end

	return nil
end

function RaidManager:IsPlayerRaiding(player)
	return self.activeConnections[player] ~= nil
end

function RaidManager:GetAttackersOnBase(defenderBaseNumber)
	local attackers = {}
	
	for attacker, connection in pairs(self.activeConnections) do
		if connection.defenderBaseNumber == defenderBaseNumber then
			table.insert(attackers, attacker)
		end
	end
	
	return attackers
end

function RaidManager:OnPlayerRemoving(player)
	-- If attacker leaves, end their raid
	if self:IsPlayerRaiding(player) then
		self:StopConnection(player, "left")
	end

	-- If defender leaves, end all raids on their base
	local baseNumber = BaseManager:GetPlayerBase(player)
	if baseNumber then
		local attackers = self:GetAttackersOnBase(baseNumber)
		for _, attacker in ipairs(attackers) do
			self:StopConnection(attacker, "defender_left")
		end
	end
	
	-- Cleanup cooldowns and processing locks
	self.flingCooldowns[player] = nil
	self.processingRequest[player] = nil
end

-- Create singleton instance
local instance = RaidManager.new()

return instance
