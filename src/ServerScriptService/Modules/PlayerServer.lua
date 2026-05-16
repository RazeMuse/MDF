-- ServerScriptService/Modules/PlayerServer.lua
-- Per-player component container
-- Add your game's components in the Initialize() function

local PlayerServer = {}
PlayerServer.__index = PlayerServer

-- Import components
local ProfileComponent = require(script.Parent.Components.ProfileComponent)
local InventoryComponent = require(script.Parent.Components.InventoryComponent)
local PlacementComponent = require(script.Parent.Components.PlacementComponent)
local DataFarmComponent = require(script.Parent.Components.DataFarmComponent)
local TutorialComponent = require(script.Parent.Components.TutorialComponent)
local AutocollectComponent = require(script.Parent.Components.AutocollectComponent)
local PlaytimeComponent = require(script.Parent.Components.PlaytimeComponent)
-- Add more component imports here as you create them

function PlayerServer.new(player, baseNumber)
	local self = setmetatable({}, PlayerServer)

	-- Core properties
	self.player = player
	self.userId = player.UserId
	self.baseNumber = baseNumber

	-- Component storage
	self.components = {}

	-- State
	self.initialized = false

	-- Initialize components
	self:Initialize()

	return self
end

function PlayerServer:Initialize()
	-- === ADD YOUR COMPONENTS HERE ===

	-- Profile component (required - handles data persistence)
	self:AddComponent("Profile", ProfileComponent.new(self))
	
	-- Inventory component (manages inventory persistence and tool restoration)
	self:AddComponent("Inventory", InventoryComponent.new(self))
	
	-- Placement component (handles item placement in base)
	self:AddComponent("Placement", PlacementComponent.new(self))
	
	-- Data farm component (handles data generation, beams, collection)
	self:AddComponent("DataFarm", DataFarmComponent.new(self))
	
	-- Autocollect component (gamepass: auto-collects data every 5 seconds)
	self:AddComponent("Autocollect", AutocollectComponent.new(self))
	
	-- Tutorial component (guides new players through core loop)
	self:AddComponent("Tutorial", TutorialComponent.new(self))
	
	-- Playtime component (tracks playtime, handles playtime reward claims)
	self:AddComponent("Playtime", PlaytimeComponent.new(self))
	-- ================================

	self.initialized = true
end


-- Add a component to this player
function PlayerServer:AddComponent(name, component)
	if self.components[name] then
		warn("[PlayerServer] Component already exists:", name)
		return
	end

	self.components[name] = component
	print("[PlayerServer] Added component:", name, "for", self.player.Name)
end

-- Get a component by name
function PlayerServer:GetComponent(name)
	return self.components[name]
end

-- Remove a component
function PlayerServer:RemoveComponent(name)
	local component = self.components[name]

	if component then
		if component.Cleanup then
			component:Cleanup()
		end
		self.components[name] = nil
		print("[PlayerServer] Removed component:", name, "for", self.player.Name)
	end
end

-- Check if player is still valid (in game)
function PlayerServer:IsValid()
	return self.player and self.player.Parent == game.Players
end

-- Get base number
function PlayerServer:GetBaseNumber()
	return self.baseNumber
end

-- Cleanup all components (called when player leaves)
function PlayerServer:Cleanup()
	print("[PlayerServer] Cleaning up for", self.player.Name)

	-- Cleanup all components
	for name, component in pairs(self.components) do
		if component and component.Cleanup then
			component:Cleanup()
		end
	end

	self.components = {}
	self.player = nil
	self.initialized = false

	print("[PlayerServer] Cleanup complete")
end

return PlayerServer
