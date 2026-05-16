-- ReplicatedStorage/Modules/LocalComponents/EventPromptComponent.lua
-- Client-side component that prompts players to RSVP to upcoming events
-- Shows Roblox's native RSVP prompt after 2 minutes of playtime

local SocialService = game:GetService("SocialService")

local EventPromptComponent = {}
EventPromptComponent.__index = EventPromptComponent

-- Configuration
local EVENT_ID = "3602178553216238194"
local PROMPT_DELAY = 120 -- 2 minutes in seconds

function EventPromptComponent.new(playerClient)
	local self = setmetatable({}, EventPromptComponent)
	print("eventcomponent initialised")
	self.playerClient = playerClient
	self.player = playerClient.player
	self.prompted = false

	return self
end

-- Called by PlayerClient when SYNC_INITIAL_DATA is received
function EventPromptComponent:OnInitialDataSynced(data)
	-- Start the timer to show event prompt
	self:StartPromptTimer()
end

function EventPromptComponent:StartPromptTimer()
	task.spawn(function()
		print("started event timer")
		-- Wait 2 minutes before showing prompt
		task.wait(PROMPT_DELAY)
		
		-- Check if already prompted this session
		if self.prompted then
			return
		end
		
		self:TryShowEventPrompt()
	end)
end

function EventPromptComponent:TryShowEventPrompt()
	-- Check current RSVP status
	local success, status = pcall(function()
		return SocialService:GetEventRsvpStatusAsync(EVENT_ID)
	end)
	
	if not success then
		warn("[EventPromptComponent] Failed to get RSVP status:", status)
		return
	end
	
	print("[EventPromptComponent] Current RSVP status:", tostring(status))
	
	-- Only prompt if player hasn't RSVP'd yet
	-- Status can be: Enum.RsvpStatus.Going, Enum.RsvpStatus.NotGoing, Enum.RsvpStatus.None
	if status == Enum.RsvpStatus.Going then
		print("[EventPromptComponent] Player already RSVP'd, skipping prompt")
		return
	end
	
	-- Show the native RSVP prompt
	self:ShowRsvpPrompt()
end

function EventPromptComponent:ShowRsvpPrompt()
	self.prompted = true
	
	local success, result = pcall(function()
		return SocialService:PromptRsvpToEventAsync(EVENT_ID)
	end)
	
	if success then
		print("[EventPromptComponent] RSVP prompt result:", tostring(result))
	else
		warn("[EventPromptComponent] Failed to show RSVP prompt:", result)
	end
end

function EventPromptComponent:Cleanup()
	-- Nothing to clean up
end

return EventPromptComponent
