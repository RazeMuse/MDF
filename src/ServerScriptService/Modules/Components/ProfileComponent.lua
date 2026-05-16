-- ServerScriptService/Modules/Components/ProfileComponent.lua
-- Handles player data persistence using ProfileStore

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseComponent = require(script.Parent.BaseComponent)
local ProfileTemplate = require(ServerScriptService.Data.ProfileTemplate)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local ProfileStore -- Lazy loaded

local ProfileComponent = setmetatable({}, BaseComponent)
ProfileComponent.__index = ProfileComponent

-- Configuration
local PROFILE_STORE_NAME = "PlayerData_v1"
local PROFILE_STORE_SCOPE = "Production"
local PROFILE_SAVE_INTERVAL = 30 -- seconds

function ProfileComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, ProfileComponent)

	self.componentName = "ProfileComponent"
	self.profile = nil
	self.profileStore = nil
	self.isLoaded = false

	-- Load ProfileStore library if not already loaded
	if not ProfileStore then
		local success, result = pcall(function()
			ProfileStore = require(ServerScriptService.Data.ProfileStore)
		end)

		if not success then
			error("[ProfileComponent] Failed to load ProfileStore: " .. tostring(result))
		end
	end

	-- Create/Get ProfileStore instance
	self.profileStore = ProfileStore.New(PROFILE_STORE_NAME, ProfileTemplate, PROFILE_STORE_SCOPE)

	-- Auto-initialize
	self:Initialize()

	return self
end

function ProfileComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Listen for client requesting initial data (client-pull model)
	local connection = RemoteService:Connect(
		RemoteDefinitions.Events.REQUEST_INITIAL_DATA,
		function(requestingPlayer)
			if requestingPlayer ~= self.player then return end
			
			-- Wait for profile if not loaded yet (with timeout)
			if not self:WaitForProfile(30) then
				warn("[ProfileComponent] Profile timeout for", self.player.Name)
				return
			end
		
			-- Send data to client (single event handles everything)
			self:SyncInitialData()
			print("[ProfileComponent] Sent initial data to", self.player.Name)
		end
	)
	self:AddConnection(connection)

	-- Load profile asynchronously
	task.spawn(function()
		self:LoadProfile()
	end)
end

function ProfileComponent:LoadProfile()
	print("[ProfileComponent] Loading profile for", self.player.Name)

	-- Start loading profile
	local profile = self.profileStore:StartSessionAsync(
		tostring(self.player.UserId),
		{
			Cancel = function()
				return not self:IsPlayerValid()
			end
		}
	)

	if not profile then
		if self:IsPlayerValid() then
			self.player:Kick("Failed to load your data. Please try again.")
		end
		return
	end

	-- Store profile reference
	self.profile = profile

	-- Initialize/merge profile data with template (adds new fields)
	self:InitializeProfileData(self.profile.Data)

	-- Update display name
	profile.Data.displayName = self.player.DisplayName

	-- Handle new player
	if profile.Data.timestamps.firstJoined == 0 then
		profile.Data.timestamps.firstJoined = os.time()
		print("[ProfileComponent] New player detected:", self.player.Name)
	end

	-- NOTE: lastSave is updated by DataFarmComponent AFTER calculating offline progress
	-- to avoid race condition where offline seconds = 0

	-- Mark as loaded
	self.isLoaded = true

	-- Fire event for other components
	GameEvents.ProfileLoaded:Fire(self.player)

	-- NOTE: Initial data is now sent via client-pull model
	-- Client fires REQUEST_INITIAL_DATA, server responds with PROFILE_LOADED + SYNC_INITIAL_DATA
	-- Setup auto-save
	self:SetupAutoSave()

	print("[ProfileComponent] Profile loaded successfully for", self.player.Name)
end

-- Deep merge: adds new template fields to existing profile data
function ProfileComponent:DeepMerge(target, source)
	for key, value in pairs(source) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			self:DeepMerge(target[key], value)
		else
			-- Only set if target doesn't have this key
			if target[key] == nil then
				target[key] = value
			end
		end
	end
end

-- Initialize profile data with template defaults
function ProfileComponent:InitializeProfileData(profileData)
	self:DeepMerge(profileData, ProfileTemplate)
end

-- Get profile data (safe copy for external use)
function ProfileComponent:GetProfileData()
	if not self.profile then
		return nil
	end
	return self:DeepCopy(self.profile.Data)
end

-- Get profile data reference (for server components to modify directly)
function ProfileComponent:GetProfileDataRef()
	if not self.profile then
		return nil
	end
	return self.profile.Data
end

-- Deep copy utility
function ProfileComponent:DeepCopy(t)
	if type(t) ~= "table" then
		return t
	end
	local copy = {}
	for k, v in pairs(t) do
		copy[k] = self:DeepCopy(v)
	end
	return copy
end

-- Check if profile is loaded
function ProfileComponent:IsLoaded()
	return self.isLoaded and self.profile ~= nil
end

-- Wait for profile to load (with timeout)
function ProfileComponent:WaitForProfile(timeout)
	timeout = timeout or 10
	local startTime = tick()

	while not self:IsLoaded() do
		if tick() - startTime > timeout then
			return false
		end
		task.wait(0.1)
	end

	return true
end

-- Send initial data to client
function ProfileComponent:SyncInitialData()
	if not self.profile then
		warn("[ProfileComponent] Cannot sync data - profile not loaded")
		return
	end

	local baseNumber = self.playerServer:GetBaseNumber()

	-- Send only what the client needs
	local dataToSync = {
		baseNumber = baseNumber,
		money = self.profile.Data.money,
		inventory = self.profile.Data.inventory,
		groupRewardClaimed = self.profile.Data.groupRewardClaimed,
		hasSeenFavouritePrompt = self.profile.Data.hasSeenFavouritePrompt,
		invitedFriends = self.profile.Data.invitedFriends or {},
	}

	RemoteService:FireClient(
		self.player,
		RemoteDefinitions.Events.SYNC_INITIAL_DATA,
		dataToSync
	)

	print("[ProfileComponent] Synced initial data for", self.player.Name)
end

-- Setup auto-save at intervals
function ProfileComponent:SetupAutoSave()
	local thread = task.spawn(function()
		while self:IsPlayerValid() and self.isLoaded do
			task.wait(PROFILE_SAVE_INTERVAL)

			if self.profile then
				self.profile.Data.timestamps.lastSave = os.time()
				print("[ProfileComponent] Auto-saved profile for", self.player.Name)
			end
		end
	end)

	-- Store for cleanup
	self:AddConnection({
		Connected = true,
		Disconnect = function()
			task.cancel(thread)
		end
	})
end

-- Save and prepare for release
function ProfileComponent:SaveAndRelease()
	if self.profile then
		self.profile.Data.timestamps.lastSave = os.time()
		print("[ProfileComponent] Saved profile for", self.player.Name)
	end
end

-- Cleanup
function ProfileComponent:Cleanup()
	-- Save before cleanup
	self:SaveAndRelease()

	-- End ProfileStore session
	if self.profile then
		self.profile:EndSession()
		self.profile = nil
	end

	self.isLoaded = false

	BaseComponent.Cleanup(self)
end

return ProfileComponent
