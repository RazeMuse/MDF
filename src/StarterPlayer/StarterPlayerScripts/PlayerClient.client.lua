-- StarterPlayer/StarterPlayerScripts/PlayerClient.lua
-- Client-side player handler - component container (mirrors PlayerServer)
-- This is a LocalScript that auto-runs when player joins

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("RemoteService"))

-- Import client components
local LikePromptComponent = require(ReplicatedStorage.Modules.LocalComponents.LikePromptComponent)
local TeleportComponent = require(ReplicatedStorage.Modules.LocalComponents.TeleportComponent)
local ShopComponent = require(ReplicatedStorage.Modules.LocalComponents.ShopComponent)
local MoneyComponent = require(ReplicatedStorage.Modules.LocalComponents.MoneyComponent)
local NotificationComponent = require(ReplicatedStorage.Modules.LocalComponents.NotificationComponent)
local NotificationComponent = require(ReplicatedStorage.Modules.LocalComponents.NotificationComponent)
local PlacementController = require(ReplicatedStorage.Modules.LocalComponents.PlacementController)
local TutorialComponent = require(ReplicatedStorage.Modules.LocalComponents.TutorialComponent)
local CollectionEffectsComponent = require(ReplicatedStorage.Modules.LocalComponents.CollectionEffectsComponent)
local GroupRewardComponent = require(ReplicatedStorage.Modules.LocalComponents.GroupRewardComponent)
local EventPromptComponent = require(ReplicatedStorage.Modules.LocalComponents.EventPromptComponent)
local InviteFriendsComponent = require(ReplicatedStorage.Modules.LocalComponents.InviteFriendsComponent)
local AutocollectButtonComponent = require(ReplicatedStorage.Modules.LocalComponents.AutocollectButtonComponent)
local PlaytimeUIComponent = require(ReplicatedStorage.Modules.LocalComponents.PlaytimeUIComponent)
local LeaderboardSignpostComponent = require(ReplicatedStorage.Modules.LocalComponents.LeaderboardSignpostComponent)
local PlayerClient = {}
PlayerClient.__index = PlayerClient

-- Get local player
local player = Players.LocalPlayer

function PlayerClient.new()
	local self = setmetatable({}, PlayerClient)

	-- Core properties
	self.player = player
	self.character = nil
	self.humanoid = nil
	self.baseNumber = nil

	-- Component storage
	self.components = {}

	-- State
	self.initialized = false
	self.profileLoaded = false
	self.syncedData = nil  -- Cached data from SYNC_INITIAL_DATA

	-- Initialize
	self:Initialize()

	return self
end

function PlayerClient:Initialize()
	print("[PlayerClient] Initializing")
	
	-- IMPORTANT: Connect remote listeners BEFORE creating components
	-- This ensures data is cached even if server sends it immediately
	
	-- Listen for initial data sync from server (includes baseNumber, money, inventory)
	-- This single event signals profile is loaded AND provides the data
	RemoteService:Connect(RemoteDefinitions.Events.SYNC_INITIAL_DATA, function(data)
		-- Cache all synced data
		self.syncedData = data
		self.baseNumber = data.baseNumber
		self.profileLoaded = true
		
		-- Set attribute on player for cross-script access (e.g., tools)
		player:SetAttribute("BaseNumber", data.baseNumber)
		
		-- Notify all components that initial data is available
		for name, component in pairs(self.components) do
			if component.OnInitialDataSynced then
				component:OnInitialDataSynced(data)
			end
		end
		
		-- Notify all components that profile is ready (for components using this hook)
		for name, component in pairs(self.components) do
			if component.OnProfileLoaded then
				component:OnProfileLoaded()
			end
		end
		
		print("[PlayerClient] Initial data synced, base:", self.baseNumber)
	end)
	
	-- Request initial data from server (client-pull model)
	-- Server will wait for profile to load if needed, then respond
	RemoteService:FireServer(RemoteDefinitions.Events.REQUEST_INITIAL_DATA)
	
	-- === ADD YOUR CLIENT COMPONENTS HERE ===
	self:AddComponent("LikePrompt", LikePromptComponent.new(self))
	self:AddComponent("Teleport", TeleportComponent.new(self))
	self:AddComponent("Shop", ShopComponent.new(self))
	self:AddComponent("Money", MoneyComponent.new(self))
	self:AddComponent("Notification", NotificationComponent.new(self))
	self:AddComponent("Placement", PlacementController.new(self))
	self:AddComponent("Tutorial", TutorialComponent.new(self))
	self:AddComponent("CollectionEffects", CollectionEffectsComponent.new(self))
	self:AddComponent("GroupReward", GroupRewardComponent.new(self))
	self:AddComponent("EventPrompt", EventPromptComponent.new(self))
	self:AddComponent("InviteFriends", InviteFriendsComponent.new(self))
	self:AddComponent("AutocollectButton", AutocollectButtonComponent.new(self))
	self:AddComponent("PlaytimeUI", PlaytimeUIComponent.new(self))
	self:AddComponent("LeaderboardSignpost", LeaderboardSignpostComponent.new(self))
	-- =======================================

	-- Wait for character
	self.character = player.Character or player.CharacterAdded:Wait()
	self.humanoid = self.character:WaitForChild("Humanoid")

	-- Handle character respawn
	player.CharacterAdded:Connect(function(character)
		self.character = character
		self.humanoid = character:WaitForChild("Humanoid")

		-- Notify components of character change
		for name, component in pairs(self.components) do
			if component.OnCharacterAdded then
				component:OnCharacterAdded(character)
			end
		end
	end)

	self.initialized = true
	print("[PlayerClient] Initialized successfully")
end


-- Add a component
function PlayerClient:AddComponent(name, component)
	if self.components[name] then
		warn("[PlayerClient] Component already exists:", name)
		return
	end

	self.components[name] = component

	-- If data already synced, notify component immediately
	if self.syncedData and component.OnInitialDataSynced then
		component:OnInitialDataSynced(self.syncedData)
	end

	-- If profile already loaded, notify component
	if self.profileLoaded and component.OnProfileLoaded then
		component:OnProfileLoaded()
	end

	print("[PlayerClient] Added component:", name)
end

-- Get a component by name
function PlayerClient:GetComponent(name)
	return self.components[name]
end

-- Remove a component
function PlayerClient:RemoveComponent(name)
	local component = self.components[name]

	if component then
		if component.Cleanup then
			component:Cleanup()
		end
		self.components[name] = nil
		print("[PlayerClient] Removed component:", name)
	end
end

-- Check if profile is loaded
function PlayerClient:IsProfileLoaded()
	return self.profileLoaded
end

-- Get base number
function PlayerClient:GetBaseNumber()
	return self.baseNumber
end

-- Get cached synced data
function PlayerClient:GetSyncedData()
	return self.syncedData
end

-- Cleanup all components
function PlayerClient:Cleanup()
	for name, component in pairs(self.components) do
		if component and component.Cleanup then
			component:Cleanup()
		end
	end

	self.components = {}
	self.initialized = false

	print("[PlayerClient] Cleaned up")
end

-- Create singleton instance
local instance = PlayerClient.new()

-- Handle cleanup when script is destroyed
script.AncestryChanged:Connect(function()
	if not script.Parent then
		instance:Cleanup()
	end
end)

return instance
