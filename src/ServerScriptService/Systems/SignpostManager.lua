-- ServerScriptService/Systems/SignpostManager.lua
-- Manages signpost displays for player bases
-- Updates player info, avatar, and likes on signposts

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local BaseManager = require(ServerScriptService.Systems.BaseManager)

-- Lazy load to avoid circular dependency
local PlayerServerManager

local SignpostManager = {}

-- Configuration
local MAX_BASES = 8
local THUMBNAIL_TYPE = Enum.ThumbnailType.HeadShot
local THUMBNAIL_SIZE = Enum.ThumbnailSize.Size150x150

-- Cache signpost references
local signposts = {} -- [baseNumber] = { frame, emptyFrame, displayPic, usernameLabel, likesLabel }
local dataSignposts = {} -- [baseNumber] = { surfaceGui }

-- Format number for display (0-999 as-is, 1k+, 1M+, etc.)
function SignpostManager:FormatNumber(num)
	if num < 1000 then
		return tostring(num)
	elseif num < 10000 then
		-- 1.0k - 9.9k
		local formatted = math.floor(num / 100) / 10
		return string.format("%.1fk", formatted):gsub("%.0k", "k")
	elseif num < 1000000 then
		-- 10k - 999k
		return math.floor(num / 1000) .. "k"
	elseif num < 10000000 then
		-- 1.0M - 9.9M
		local formatted = math.floor(num / 100000) / 10
		return string.format("%.1fM", formatted):gsub("%.0M", "M")
	else
		-- 10M+
		return math.floor(num / 1000000) .. "M"
	end
end

-- Initialize signpost cache
function SignpostManager:Initialize()
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		warn("[SignpostManager] Bases folder not found in Workspace!")
		return
	end

	for i = 1, MAX_BASES do
		local baseName = "Base" .. i
		local base = basesFolder:FindFirstChild(baseName)

		if base then
			-- Cache regular Signpost
			local signpost = base:FindFirstChild("Signpost")
			if signpost then
				local head = signpost:FindFirstChild("Head")
				if head then
					local surfaceGui = head:FindFirstChild("SurfaceGui")
					if surfaceGui then
						local frame = surfaceGui:FindFirstChild("Frame")
						local emptyFrame = surfaceGui:FindFirstChild("EmptyFrame")

						if frame and emptyFrame then
							signposts[i] = {
								frame = frame,
								emptyFrame = emptyFrame,
								displayPic = frame:FindFirstChild("DisplayPic"),
								usernameLabel = frame:FindFirstChild("UsernameLabel"),
								likesLabel = frame:FindFirstChild("LikesLabel"),
							}
						else
							warn("[SignpostManager] Frame or EmptyFrame not found for", baseName)
						end
					end
				end
			else
				warn("[SignpostManager] Signpost not found for", baseName)
			end

			-- Cache DataSignpost and set initially hidden
			local dataSignpost = base:FindFirstChild("DataSignpost")
			if dataSignpost then
				local head = dataSignpost:FindFirstChild("Head")
				if head then
					local surfaceGui = head:FindFirstChild("SurfaceGui")
					if surfaceGui then
						dataSignposts[i] = {
							surfaceGui = surfaceGui,
						}
						-- Start with signpost hidden (no player assigned)
						surfaceGui.Enabled = false
					end
				end
			end
		end
	end

	print("[SignpostManager] Initialized with", self:CountSignposts(), "signposts")
end

function SignpostManager:CountSignposts()
	local count = 0
	for _ in pairs(signposts) do
		count = count + 1
	end
	return count
end

-- Get player thumbnail URL
function SignpostManager:GetPlayerThumbnail(player)
	local success, content = pcall(function()
		return Players:GetUserThumbnailAsync(player.UserId, THUMBNAIL_TYPE, THUMBNAIL_SIZE)
	end)

	if success then
		return content
	else
		warn("[SignpostManager] Failed to get thumbnail for", player.Name)
		return ""
	end
end

-- Get player's receivedLikes from profile
function SignpostManager:GetPlayerLikes(player)
	-- Lazy load PlayerServerManager to avoid circular dependency
	if not PlayerServerManager then
		PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	end

	local playerServer = PlayerServerManager.GetPlayerServer(player)
	if not playerServer then
		return 0
	end

	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		return 0
	end

	local profileData = profileComponent:GetProfileDataRef()
	if profileData then
		return profileData.receivedLikes or 0
	end

	return 0
end

-- Update signpost when player is assigned to a base
function SignpostManager:UpdateSignpost(baseNumber, player)
	local signpost = signposts[baseNumber]
	if not signpost then
		warn("[SignpostManager] No signpost cached for base", baseNumber)
		return
	end

	-- Show occupied frame, hide empty frame
	signpost.frame.Visible = true
	signpost.emptyFrame.Visible = false

	-- Update display picture
	if signpost.displayPic then
		task.spawn(function()
			local thumbnail = self:GetPlayerThumbnail(player)
			if thumbnail and thumbnail ~= "" then
				signpost.displayPic.Image = thumbnail
			end
		end)
	end

	-- Update username label
	if signpost.usernameLabel then
		signpost.usernameLabel.Text = player.DisplayName .. "'s"
	end

	-- Update likes label
	if signpost.likesLabel then
		local likes = self:GetPlayerLikes(player)
		signpost.likesLabel.Text = self:FormatNumber(likes)
	end

	print("[SignpostManager] Updated signpost for base", baseNumber, "-", player.Name)
end

-- Clear signpost when player leaves
function SignpostManager:ClearSignpost(baseNumber)
	local signpost = signposts[baseNumber]
	if not signpost then
		warn("[SignpostManager] No signpost cached for base", baseNumber)
		return
	end

	-- Hide occupied frame, show empty frame
	signpost.frame.Visible = false
	signpost.emptyFrame.Visible = true

	-- Clear display picture
	if signpost.displayPic then
		signpost.displayPic.Image = ""
	end

	-- Clear username label
	if signpost.usernameLabel then
		signpost.usernameLabel.Text = "username's"
	end

	-- Reset likes label
	if signpost.likesLabel then
		signpost.likesLabel.Text = "0"
	end

	print("[SignpostManager] Cleared signpost for base", baseNumber)
end

-- Update only the likes display for a player
function SignpostManager:UpdateLikesDisplay(baseNumber, likeCount)
	local signpost = signposts[baseNumber]
	if not signpost then
		return
	end

	if signpost.likesLabel then
		signpost.likesLabel.Text = self:FormatNumber(likeCount)
	end
end

-- Show DataSignpost when player is assigned to a base
function SignpostManager:ShowDataSignpost(baseNumber)
	local dataSignpost = dataSignposts[baseNumber]
	if not dataSignpost then return end

	if dataSignpost.surfaceGui then
		dataSignpost.surfaceGui.Enabled = true
	end
end

-- Hide DataSignpost when player leaves
function SignpostManager:HideDataSignpost(baseNumber)
	local dataSignpost = dataSignposts[baseNumber]
	if not dataSignpost then return end

	if dataSignpost.surfaceGui then
		dataSignpost.surfaceGui.Enabled = false
	end
end

-- Connect to game events
function SignpostManager:ConnectEvents()
	-- When a player is assigned a base
	GameEvents.BaseAssigned.Event:Connect(function(player, baseNumber)
		-- Show DataSignpost immediately
		self:ShowDataSignpost(baseNumber)
		
		-- Wait a moment for profile to potentially load before updating regular signpost
		task.delay(0.5, function()
			self:UpdateSignpost(baseNumber, player)
		end)
	end)

	-- When a player's base is released
	GameEvents.BaseReleased.Event:Connect(function(player, baseNumber)
		self:ClearSignpost(baseNumber)
		self:HideDataSignpost(baseNumber)
	end)

	-- When a player's likes are updated
	GameEvents.PlayerLikesUpdated.Event:Connect(function(player, newLikeCount)
		local baseNumber = BaseManager:GetPlayerBase(player)
		if baseNumber then
			self:UpdateLikesDisplay(baseNumber, newLikeCount)
		end
	end)

	-- Also update signpost when profile loads (in case base was assigned before profile loaded)
	GameEvents.ProfileLoaded.Event:Connect(function(player)
		local baseNumber = BaseManager:GetPlayerBase(player)
		if baseNumber then
			self:UpdateSignpost(baseNumber, player)
		end
	end)
end

-- Initialize the manager
SignpostManager:Initialize()
SignpostManager:ConnectEvents()

print("[SignpostManager] Ready")

return SignpostManager
