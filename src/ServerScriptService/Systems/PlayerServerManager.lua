-- ServerScriptService/Systems/PlayerServerManager.lua
-- Entry point: Manages PlayerServer instances for each player
-- This module auto-initializes when required

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local PlayerServer = require(ServerScriptService.Modules.PlayerServer)
local BaseManager = require(ServerScriptService.Systems.BaseManager)

-- Storage for active PlayerServer instances
local playerServers = {}

-- Handle player joining
local function onPlayerAdded(player)
	print("[PlayerServerManager] Player joined:", player.Name)

	-- Assign a base slot (1-8)
	local baseNumber = BaseManager:AssignBase(player)

	if not baseNumber then
		player:Kick("Server is full. Please try another server.")
		return
	end

	-- Create PlayerServer instance (this creates all components)
	local playerServer = PlayerServer.new(player, baseNumber)

	-- Store instance
	playerServers[player] = playerServer

	-- Handle character spawning
	local function onCharacterAdded(character)
		-- Get spawn position for assigned base
		local spawnCFrame = BaseManager:GetBaseSpawnCFrame(baseNumber)

		-- Teleport character (use FindFirstChild first to avoid yielding)
		local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
		if humanoidRootPart then
			humanoidRootPart.CFrame = spawnCFrame
		else
			-- Wait for HumanoidRootPart only if not immediately available
			humanoidRootPart = character:WaitForChild("HumanoidRootPart")
			if humanoidRootPart then
				humanoidRootPart.CFrame = spawnCFrame
			end
		end

		print("[PlayerServerManager] Spawned", player.Name, "at base", baseNumber)
	end

	-- Connect character added
	player.CharacterAdded:Connect(onCharacterAdded)

	-- Handle existing character (if player loaded before this ran)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end
end

-- Handle player leaving
local function onPlayerRemoving(player)
	print("[PlayerServerManager] Player leaving:", player.Name)

	local playerServer = playerServers[player]

	if playerServer then
		-- Free the base slot
		BaseManager:FreeBase(player)

		-- Cleanup PlayerServer and all components
		playerServer:Cleanup()

		-- Remove from storage
		playerServers[player] = nil
	end
end

-- Get PlayerServer for a player (used by other systems)
local function getPlayerServer(player)
	return playerServers[player]
end

-- Module interface
local PlayerServerManager = {
	GetPlayerServer = getPlayerServer
}

-- Connect events
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

-- Handle existing players (for Studio testing with Run mode)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

print("[PlayerServerManager] Initialized")

return PlayerServerManager
