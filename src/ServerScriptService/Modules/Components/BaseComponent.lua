-- ServerScriptService/Modules/Components/BaseComponent.lua
-- Base class for all player components
-- Extend this class for your game-specific components

local BaseComponent = {}
BaseComponent.__index = BaseComponent

function BaseComponent.new(playerServer)
	local self = setmetatable({}, BaseComponent)

	-- References
	self.playerServer = playerServer
	self.player = playerServer.player

	-- Component state
	self.componentName = "BaseComponent"
	self.initialized = false
	self.connections = {} -- Store RBXScriptConnections for cleanup

	return self
end

-- Initialize the component (override in child classes)
function BaseComponent:Initialize()
	if self.initialized then
		return
	end
	self.initialized = true
end

-- Add a connection to be cleaned up later
function BaseComponent:AddConnection(connection)
	if connection then
		table.insert(self.connections, connection)
	end
end

-- Clean up all connections
function BaseComponent:CleanupConnections()
	for _, connection in ipairs(self.connections) do
		if connection and connection.Connected then
			connection:Disconnect()
		end
	end
	self.connections = {}
end

-- Get player profile data (shortcut)
function BaseComponent:GetProfile()
	local profileComponent = self.playerServer:GetComponent("Profile")
	if profileComponent then
		return profileComponent:GetProfileDataRef()
	end
	return nil
end

-- Check if player is still valid (in game)
function BaseComponent:IsPlayerValid()
	return self.player and self.player.Parent == game.Players
end

-- Safe wrapper for player-specific operations
function BaseComponent:SafeExecute(operation, ...)
	if not self:IsPlayerValid() then
		return false, "Player no longer valid"
	end

	local success, result = pcall(operation, self, ...)
	if not success then
		warn("[" .. self.componentName .. "] Error:", result)
		return false, result
	end

	return true, result
end

-- Cleanup method (override in child classes, but call parent)
function BaseComponent:Cleanup()
	self:CleanupConnections()
	self.initialized = false
	print("[BaseComponent] Cleaned up:", self.componentName)
end

-- Destroy the component
function BaseComponent:Destroy()
	self:Cleanup()
	setmetatable(self, nil)
end

return BaseComponent
