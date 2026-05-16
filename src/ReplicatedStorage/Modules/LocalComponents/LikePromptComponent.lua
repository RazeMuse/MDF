-- ReplicatedStorage/Modules/LocalComponents/LikePromptComponent.lua
-- Client-side component that:
-- 1. Disables the like ProximityPrompt on player's own base
-- 2. Shows the favourite game prompt after 4 minutes (once ever, saved to profile)

local AvatarEditorService = game:GetService("AvatarEditorService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

local LikePromptComponent = {}
LikePromptComponent.__index = LikePromptComponent

-- Configuration
local FAVOURITE_PROMPT_DELAY = 240 -- 4 minutes in seconds

function LikePromptComponent.new(playerClient)
	local self = setmetatable({}, LikePromptComponent)

	self.playerClient = playerClient
	self.baseNumber = nil
	self.hasSeenFavouritePrompt = false
	self.favouritePrompted = false

	return self
end

-- Called by PlayerClient when SYNC_INITIAL_DATA is received
function LikePromptComponent:OnInitialDataSynced(data)
	if data.baseNumber then
		self:SetBaseNumber(data.baseNumber)
	end
	
	-- Check if player has already seen the favourite prompt
	self.hasSeenFavouritePrompt = data.hasSeenFavouritePrompt or false
	
	-- Only start the timer if they haven't seen it before
	if not self.hasSeenFavouritePrompt then
		self:StartFavouritePromptTimer()
	else
		print("[LikePromptComponent] Favourite prompt already seen, skipping")
	end
end

-- Disable the prompt on our own base
function LikePromptComponent:SetBaseNumber(baseNumber)
	self.baseNumber = baseNumber

	-- Find and disable the prompt on our own base using WaitForChild for reliability
	task.spawn(function()
		local basesFolder = Workspace:WaitForChild("Bases")
		local base = basesFolder:WaitForChild("Base" .. baseNumber)
		local signpost = base:WaitForChild("Signpost")
		local head = signpost:WaitForChild("Head")
		local prompt = head:WaitForChild("ProximityPrompt")
		
		prompt.Enabled = false
		print("[LikePromptComponent] Disabled prompt on own base:", baseNumber)
	end)
end

function LikePromptComponent:StartFavouritePromptTimer()
	task.spawn(function()
		-- Wait 4 minutes before showing prompt
		task.wait(FAVOURITE_PROMPT_DELAY)
		
		-- Check if already prompted this session
		if self.favouritePrompted then
			return
		end
		
		self:ShowFavouritePrompt()
	end)
end

function LikePromptComponent:ShowFavouritePrompt()
	self.favouritePrompted = true
	
	local success, result = pcall(function()
		-- Use AvatarEditorService with PlaceId (not UniverseId/GameId)
		AvatarEditorService:PromptSetFavorite(game.PlaceId, Enum.AvatarItemType.Asset, true)
	end)
	
	if success then
		print("[LikePromptComponent] Favourite prompt shown")
		
		-- Mark as seen in profile (server-side)
		RemoteService:FireServer(RemoteDefinitions.Events.MARK_FAVOURITE_PROMPT_SEEN)
	else
		warn("[LikePromptComponent] Failed to show favourite prompt:", result)
	end
end

function LikePromptComponent:Cleanup()
	-- Nothing to clean up
end

return LikePromptComponent
