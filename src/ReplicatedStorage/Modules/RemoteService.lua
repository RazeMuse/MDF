-- ReplicatedStorage/Modules/RemoteService.lua
-- Handles creation and management of RemoteEvents and RemoteFunctions
-- This is a utility wrapper - works on both client and server

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)

local RemoteService = {}
RemoteService.__index = RemoteService

-- Cache for created remotes
local remoteEvents = {}
local remoteFunctions = {}
local remotesFolder

-- Initialize the service (server only)
function RemoteService:Initialize()
	-- Create or find remotes folder
	remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotesFolder then
		remotesFolder = Instance.new("Folder")
		remotesFolder.Name = "Remotes"
		remotesFolder.Parent = ReplicatedStorage
	end

	-- Create all RemoteEvents from definitions
	for name, eventName in pairs(RemoteDefinitions.Events) do
		self:CreateRemoteEvent(eventName)
	end

	-- Create all RemoteFunctions from definitions
	for name, functionName in pairs(RemoteDefinitions.Functions) do
		self:CreateRemoteFunction(functionName)
	end

	print("[RemoteService] Initialized with", #remotesFolder:GetChildren(), "remotes")
end

-- Create a RemoteEvent
function RemoteService:CreateRemoteEvent(name)
	if remoteEvents[name] then
		return remoteEvents[name]
	end

	local remote = remotesFolder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = remotesFolder
	end

	remoteEvents[name] = remote
	return remote
end

-- Create a RemoteFunction
function RemoteService:CreateRemoteFunction(name)
	if remoteFunctions[name] then
		return remoteFunctions[name]
	end

	local remote = remotesFolder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = remotesFolder
	end

	remoteFunctions[name] = remote
	return remote
end

-- Get a RemoteEvent
function RemoteService:GetRemoteEvent(name)
	local remote = remoteEvents[name]
	if not remote then
		warn("[RemoteService] RemoteEvent not found:", name)
	end
	return remote
end

-- Get a RemoteFunction
function RemoteService:GetRemoteFunction(name)
	local remote = remoteFunctions[name]
	if not remote then
		warn("[RemoteService] RemoteFunction not found:", name)
	end
	return remote
end

-- === SERVER-SIDE METHODS ===

-- Fire event to specific client
function RemoteService:FireClient(player, eventName, ...)
	if not RunService:IsServer() then
		error("[RemoteService] FireClient can only be called from server")
	end

	local remote = self:GetRemoteEvent(eventName)
	if remote and player.Parent then
		remote:FireClient(player, ...)
	end
end

-- Fire event to all clients
function RemoteService:FireAllClients(eventName, ...)
	if not RunService:IsServer() then
		error("[RemoteService] FireAllClients can only be called from server")
	end

	local remote = self:GetRemoteEvent(eventName)
	if remote then
		remote:FireAllClients(...)
	end
end

-- Set RemoteFunction callback (server only)
function RemoteService:OnServerInvoke(functionName, callback)
	if not RunService:IsServer() then
		error("[RemoteService] OnServerInvoke can only be called from server")
	end

	local remote = self:GetRemoteFunction(functionName)
	if remote then
		remote.OnServerInvoke = callback
	end
end

-- === CLIENT-SIDE METHODS ===

-- Fire event to server
function RemoteService:FireServer(eventName, ...)
	if not RunService:IsClient() then
		error("[RemoteService] FireServer can only be called from client")
	end

	local remote = self:GetRemoteEvent(eventName)
	if remote then
		remote:FireServer(...)
	end
end

-- Invoke RemoteFunction (client only)
function RemoteService:InvokeServer(functionName, ...)
	if not RunService:IsClient() then
		error("[RemoteService] InvokeServer can only be called from client")
	end

	local remote = self:GetRemoteFunction(functionName)
	if remote then
		return remote:InvokeServer(...)
	end
end

-- === SHARED METHODS ===

-- Connect to RemoteEvent (works on both client and server)
function RemoteService:Connect(eventName, callback)
	local remote = self:GetRemoteEvent(eventName)
	if not remote then
		return nil
	end

	if RunService:IsServer() then
		return remote.OnServerEvent:Connect(callback)
	else
		return remote.OnClientEvent:Connect(callback)
	end
end

-- Populate cache from existing remotes (used by client)
function RemoteService:PopulateCache()
	for _, remote in pairs(remotesFolder:GetChildren()) do
		if remote:IsA("RemoteEvent") then
			remoteEvents[remote.Name] = remote
		elseif remote:IsA("RemoteFunction") then
			remoteFunctions[remote.Name] = remote
		end
	end
end

-- Create singleton instance
local instance = setmetatable({}, RemoteService)

-- Auto-initialize based on context
if RunService:IsServer() then
	instance:Initialize()
else
	-- Client waits for remotes folder and populates cache
	remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
	instance:PopulateCache()
end

return instance
