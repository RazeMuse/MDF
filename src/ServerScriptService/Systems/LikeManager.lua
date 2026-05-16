-- ServerScriptService/Systems/LikeManager.lua
-- Manages the like/unlike system for player bases
-- Handles ProximityPrompt interactions and data updates

local Workspace = game:GetService("Workspace")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local BaseManager = require(ServerScriptService.Systems.BaseManager)

-- Lazy load to avoid circular dependency
local PlayerServerManager

local LikeManager = {}

-- Configuration
local MAX_BASES = 8
local ACTION_TEXT_LIKE = "Like"
local ACTION_TEXT_UNLIKE = "Unlike"
local OBJECT_TEXT_SUFFIX = "'s Base"

-- Cache proximity prompts: [baseNumber] = { prompt, connections }
local prompts = {}

-- Get PlayerServerManager (lazy load)
local function getPlayerServerManager()
	if not PlayerServerManager then
		PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	end
	return PlayerServerManager
end

-- Get player's profile data reference
local function getProfileData(player)
	local psm = getPlayerServerManager()
	local playerServer = psm.GetPlayerServer(player)
	if not playerServer then
		return nil
	end

	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		return nil
	end

	return profileComponent:GetProfileDataRef()
end

-- Check if player has liked a specific user's base
local function hasLiked(likerData, targetUserId)
	if not likerData or not likerData.likedBases then
		return false
	end
	return likerData.likedBases[tostring(targetUserId)] == true
end

-- Update prompt text based on player's liked state
function LikeManager:UpdatePromptForPlayer(baseNumber, player)
	local promptData = prompts[baseNumber]
	if not promptData or not promptData.prompt then
		return
	end

	local owner = BaseManager:GetBaseOccupant(baseNumber)
	if not owner then
		return
	end

	-- Can't like own base - hide prompt text indication
	if owner == player then
		promptData.prompt.ActionText = ""
		promptData.prompt.ObjectText = "Your Base"
		return
	end

	local likerData = getProfileData(player)
	local isLiked = hasLiked(likerData, owner.UserId)

	promptData.prompt.ActionText = isLiked and ACTION_TEXT_UNLIKE or ACTION_TEXT_LIKE
	promptData.prompt.ObjectText = owner.DisplayName .. OBJECT_TEXT_SUFFIX
end

-- Handle like/unlike toggle
function LikeManager:ToggleLike(player, baseNumber)
	local owner = BaseManager:GetBaseOccupant(baseNumber)

	-- Validation: base must be occupied
	if not owner then
		warn("[LikeManager] Cannot like - base", baseNumber, "is not occupied")
		return false
	end

	-- Validation: can't like own base
	if owner == player then
		warn("[LikeManager] Cannot like own base")
		return false
	end

	-- Get both players' profile data
	local likerData = getProfileData(player)
	local ownerData = getProfileData(owner)

	if not likerData then
		warn("[LikeManager] Liker profile not loaded:", player.Name)
		return false
	end

	if not ownerData then
		warn("[LikeManager] Owner profile not loaded:", owner.Name)
		return false
	end

	-- Ensure likedBases table exists
	if not likerData.likedBases then
		likerData.likedBases = {}
	end

	local targetUserIdStr = tostring(owner.UserId)
	local isCurrentlyLiked = likerData.likedBases[targetUserIdStr] == true

	if isCurrentlyLiked then
		-- Unlike
		likerData.likedBases[targetUserIdStr] = nil
		ownerData.receivedLikes = math.max(0, (ownerData.receivedLikes or 0) - 1)
		print("[LikeManager]", player.Name, "unliked", owner.Name .. "'s base")
	else
		-- Like
		likerData.likedBases[targetUserIdStr] = true
		ownerData.receivedLikes = (ownerData.receivedLikes or 0) + 1
		print("[LikeManager]", player.Name, "liked", owner.Name .. "'s base")
	end

	-- Fire event to update signpost display
	GameEvents.PlayerLikesUpdated:Fire(owner, ownerData.receivedLikes)

	-- Update prompt text for this player
	self:UpdatePromptForPlayer(baseNumber, player)

	return true
end

-- Enable prompt for an occupied base
function LikeManager:EnablePrompt(baseNumber, owner)
	local promptData = prompts[baseNumber]
	if not promptData or not promptData.prompt then
		return
	end

	promptData.prompt.Enabled = true
	promptData.prompt.ObjectText = owner.DisplayName .. OBJECT_TEXT_SUFFIX
	promptData.prompt.ActionText = ACTION_TEXT_LIKE

	print("[LikeManager] Enabled prompt for base", baseNumber)
end

-- Disable prompt for an empty base
function LikeManager:DisablePrompt(baseNumber)
	local promptData = prompts[baseNumber]
	if not promptData or not promptData.prompt then
		return
	end

	promptData.prompt.Enabled = false
	promptData.prompt.ObjectText = ""
	promptData.prompt.ActionText = ""

	print("[LikeManager] Disabled prompt for base", baseNumber)
end

-- Initialize prompt cache and connections
function LikeManager:Initialize()
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		warn("[LikeManager] Bases folder not found in Workspace!")
		return
	end

	for i = 1, MAX_BASES do
		local baseName = "Base" .. i
		local base = basesFolder:FindFirstChild(baseName)

		if base then
			local signpost = base:FindFirstChild("Signpost")
			if signpost then
				local head = signpost:FindFirstChild("Head")
				if head then
					local prompt = head:FindFirstChild("ProximityPrompt")
					if prompt then
						-- Cache prompt data
						prompts[i] = {
							prompt = prompt,
							connections = {}
						}

						-- Start disabled
						prompt.Enabled = false

						local baseNumber = i -- Capture for closure

						-- Handle prompt triggered
						local triggeredConn = prompt.Triggered:Connect(function(player)
							self:ToggleLike(player, baseNumber)
						end)
						table.insert(prompts[i].connections, triggeredConn)

						-- Handle prompt shown to update text per player
						local shownConn = prompt.PromptShown:Connect(function(player)
							self:UpdatePromptForPlayer(baseNumber, player)
						end)
						table.insert(prompts[i].connections, shownConn)
					else
						warn("[LikeManager] ProximityPrompt not found for", baseName)
					end
				end
			end
		end
	end

	print("[LikeManager] Initialized with", self:CountPrompts(), "prompts")
end

function LikeManager:CountPrompts()
	local count = 0
	for _ in pairs(prompts) do
		count = count + 1
	end
	return count
end

-- Handle favourite prompt seen (marks in player profile)
function LikeManager:MarkFavouritePromptSeen(player)
	local profileData = getProfileData(player)
	if not profileData then
		warn("[LikeManager] Profile not loaded for:", player.Name)
		return
	end
	
	profileData.hasSeenFavouritePrompt = true
	print("[LikeManager] Marked favourite prompt as seen for:", player.Name)
end

-- Connect to game events
function LikeManager:ConnectEvents()
	-- Enable prompt when base is assigned
	GameEvents.BaseAssigned.Event:Connect(function(player, baseNumber)
		self:EnablePrompt(baseNumber, player)
	end)

	-- Disable prompt when base is released
	GameEvents.BaseReleased.Event:Connect(function(player, baseNumber)
		self:DisablePrompt(baseNumber)
	end)
	
	-- Listen for favourite prompt seen from client
	RemoteService:Connect(RemoteDefinitions.Events.MARK_FAVOURITE_PROMPT_SEEN, function(player)
		self:MarkFavouritePromptSeen(player)
	end)
end

-- Initialize the manager
LikeManager:Initialize()
LikeManager:ConnectEvents()

print("[LikeManager] Ready")

return LikeManager
