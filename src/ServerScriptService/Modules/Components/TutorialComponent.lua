-- ServerScriptService/Modules/Components/TutorialComponent.lua
-- Server-side tutorial management: checks skip conditions, fires init, saves completion

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseComponent = require(script.Parent.BaseComponent)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local TutorialComponent = setmetatable({}, BaseComponent)
TutorialComponent.__index = TutorialComponent

function TutorialComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, TutorialComponent)

	self.componentName = "TutorialComponent"
	self.tutorialSent = false

	-- Auto-initialize
	self:Initialize()

	return self
end

function TutorialComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Listen for profile loaded event
	local profileConnection = GameEvents.ProfileLoaded.Event:Connect(function(player)
		if player == self.player then
			self:OnProfileLoaded()
		end
	end)
	self:AddConnection(profileConnection)

	-- Listen for tutorial complete from client
	local completeConnection = RemoteService:Connect(
		RemoteDefinitions.Events.TUTORIAL_COMPLETE,
		function(requestingPlayer)
			if requestingPlayer == self.player then
				self:OnTutorialComplete()
			end
		end
	)
	self:AddConnection(completeConnection)

	print("[TutorialComponent] Initialized for", self.player.Name)
end

-- Called when profile is loaded
function TutorialComponent:OnProfileLoaded()
	-- Prevent sending tutorial init multiple times
	if self.tutorialSent then return end
	self.tutorialSent = true

	local profile = self:GetProfile()
	if not profile then
		warn("[TutorialComponent] No profile found")
		return
	end

	-- Check skip conditions
	local shouldSkip = self:ShouldSkipTutorial(profile)

	if shouldSkip then
		-- Send skip signal to client
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.TUTORIAL_INIT, {
			skip = true
		})
		print("[TutorialComponent] Tutorial skipped for", self.player.Name)
		return
	end

	-- Determine starting step based on current state
	local startStep = self:DetermineStartStep(profile)

	-- Send tutorial init to client
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.TUTORIAL_INIT, {
		skip = false,
		step = startStep
	})

	print("[TutorialComponent] Tutorial started at step", startStep, "for", self.player.Name)
end

-- Check if tutorial should be skipped
function TutorialComponent:ShouldSkipTutorial(profile)
	-- Already completed
	if profile.tutorialCompleted then
		return true
	end

	-- Has bots in inventory
	if profile.inventory and profile.inventory.bots and #profile.inventory.bots > 0 then
		return true
	end

	-- Has cubes in inventory
	if profile.inventory and profile.inventory.cubes and #profile.inventory.cubes > 0 then
		return true
	end

	-- Has bots placed
	if profile.placedItems and profile.placedItems.bots and #profile.placedItems.bots > 0 then
		return true
	end

	-- Has cubes placed
	if profile.placedItems and profile.placedItems.cubes and #profile.placedItems.cubes > 0 then
		return true
	end

	return false
end

-- Determine which step to start at
function TutorialComponent:DetermineStartStep(profile)
	-- Default: start at step 1 (buy bot)
	-- In the future, could check partial progress if we want to resume mid-tutorial
	return 1
end

-- Called when client signals tutorial completion
function TutorialComponent:OnTutorialComplete()
	local profile = self:GetProfile()
	if not profile then
		warn("[TutorialComponent] No profile found for completion")
		return
	end

	-- Mark tutorial as completed
	profile.tutorialCompleted = true

	print("[TutorialComponent] Tutorial completed for", self.player.Name)
end

function TutorialComponent:Cleanup()
	BaseComponent.Cleanup(self)
	print("[TutorialComponent] Cleaned up for", self.player.Name)
end

return TutorialComponent
