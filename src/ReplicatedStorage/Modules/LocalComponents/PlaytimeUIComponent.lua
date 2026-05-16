-- ReplicatedStorage/Modules/LocalComponents/PlaytimeUIComponent.lua
-- Handles playtime rewards UI: badge, popup, reward items, confetti animation

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local Constants = require(ReplicatedStorage.Shared.Constants)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)

-- UI Templates
local UIFolder = ReplicatedStorage:WaitForChild("UI")
local RewardItemTemplate = UIFolder:WaitForChild("RewardItemFrame")
local EleventhRewardTemplate = UIFolder:WaitForChild("EleventhRewardFrame")
local ConfettiPieceTemplate = UIFolder:WaitForChild("ConfettiPiece")

-- Constants
local REWARDS = Constants.PlaytimeRewards
local TOTAL_REWARDS = #REWARDS

-- Animation config
local TWEEN_OPEN = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TWEEN_CLOSE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local WIGGLE_TWEEN = TweenInfo.new(0.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local BADGE_POP_OFFSET = 0.2 -- How much the badge pops up (scale)

local TOPBAR_HIDDEN_POS = UDim2.new(0.5, 0, -0.2, 0)
local TOPBAR_VISIBLE_POS = UDim2.new(0.5, 0, 0, 0)
local HOTBAR_HIDDEN_POS = UDim2.new(0.5, 0, 1.2, 0)
local HOTBAR_VISIBLE_POS = UDim2.new(0.5, 0, 0.99, -5)
local REWARDS_FRAME_POS = UDim2.new(0.5, 0, 0.4, 0) -- 0.1 higher than center

-- Confetti colors
local CONFETTI_COLORS = {
	Color3.fromRGB(255, 107, 107), -- Red
	Color3.fromRGB(255, 193, 7),   -- Yellow
	Color3.fromRGB(76, 175, 80),   -- Green
	Color3.fromRGB(33, 150, 243),  -- Blue
	Color3.fromRGB(156, 39, 176),  -- Purple
	Color3.fromRGB(255, 152, 0),   -- Orange
	Color3.fromRGB(0, 188, 212),   -- Cyan
}

local PlaytimeUIComponent = {}
PlaytimeUIComponent.__index = PlaytimeUIComponent

function PlaytimeUIComponent.new(playerClient)
	local self = setmetatable({}, PlaytimeUIComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- State
	self.isOpen = false
	self.isAnimating = false
	self.syncedSeconds = 0      -- Last synced value from server
	self.lastSyncTime = 0       -- os.clock() when we last synced
	self.claimedRewards = {}
	self.allClaimed = false
	self.rewardItems = {} -- {[tier] = frame}

	-- UI References
	self.giftsButton = nil
	self.notificationBadge = nil
	self.playtimeGUI = nil
	self.rewardsFrame = nil
	self.rewardsContainer = nil
	self.closeButton = nil
	self.confettiContainer = nil
	self.topBar = nil
	self.hotBar = nil
	self.blur = nil

	-- Animation state
	self.wiggleTween = nil
	self.badgePopTween = nil
	self.originalBadgePosition = nil
	self.originalSize = nil
	self.timerThread = nil -- For updating timers while frame is open
	self.timerThread = nil -- For updating timers while frame is open

	self:Initialize()
	return self
end

function PlaytimeUIComponent:Initialize()
	-- Get UI references
	local playerGui = self.player:WaitForChild("PlayerGui")

	-- MainGUI elements
	local mainGUI = playerGui:WaitForChild("MainGUI", 10)
	if mainGUI then
		self.topBar = mainGUI:FindFirstChild("TopBar")
		local rightFrame = mainGUI:FindFirstChild("RightFrame")
		if rightFrame then
			local giftsWrapper = rightFrame:FindFirstChild("GiftsWrapperFrame")
			if giftsWrapper then
				self.giftsButton = giftsWrapper:FindFirstChild("GiftsButton")
				if self.giftsButton then
					self.notificationBadge = self.giftsButton:FindFirstChild("NotificationBadge")
					if self.notificationBadge then
						self.originalBadgePosition = self.notificationBadge.Position
					end
				end
			end
		end
	end

	-- Custom Inventory hotbar
	local customInventory = playerGui:WaitForChild("Custom Inventory", 10)
	if customInventory then
		self.hotBar = customInventory:FindFirstChild("hotBar")
	end

	-- PlaytimeGUI elements
	self.playtimeGUI = playerGui:WaitForChild("PlaytimeGUI", 10)
	if self.playtimeGUI then
		self.rewardsFrame = self.playtimeGUI:FindFirstChild("PlaytimeRewardsFrame")
		self.confettiContainer = self.playtimeGUI:FindFirstChild("ConfettiContainer")

		if self.rewardsFrame then
			self.originalSize = self.rewardsFrame.Size
			self.rewardsFrame.Visible = false

			self.rewardsContainer = self.rewardsFrame:FindFirstChild("RewardsContainer")

			local headingFrame = self.rewardsFrame:FindFirstChild("HeadingFrame")
			if headingFrame then
				self.closeButton = headingFrame:FindFirstChild("CloseButton")
			end
		end
	end

	-- Get blur effect
	self.blur = Lighting:FindFirstChild("Blur")

	-- Connect GiftsButton click
	if self.giftsButton then
		local conn = self.giftsButton.Activated:Connect(function()
			self:ToggleFrame()
		end)
		table.insert(self.connections, conn)
	end

	-- Connect CloseButton click
	if self.closeButton then
		local conn = self.closeButton.Activated:Connect(function()
			self:CloseFrame()
		end)
		table.insert(self.connections, conn)
	end

	-- Connect remote events
	local initConn = RemoteService:Connect(RemoteDefinitions.Events.PLAYTIME_INIT, function(data)
		self:OnPlaytimeInit(data)
	end)
	if initConn then table.insert(self.connections, initConn) end

	local updateConn = RemoteService:Connect(RemoteDefinitions.Events.PLAYTIME_UPDATE, function(data)
		self:OnPlaytimeUpdate(data)
	end)
	if updateConn then table.insert(self.connections, updateConn) end

	local claimedConn = RemoteService:Connect(RemoteDefinitions.Events.PLAYTIME_REWARD_CLAIMED, function(data)
		self:OnRewardClaimed(data)
	end)
	if claimedConn then table.insert(self.connections, claimedConn) end

	-- Hide badge initially
	if self.notificationBadge then
		self.notificationBadge.Visible = false
	end

	print("[PlaytimeUIComponent] Initialized")
end
-- Called when server sends initial playtime state
function PlaytimeUIComponent:OnPlaytimeInit(data)
	if not data then return end

	self.syncedSeconds = data.totalSeconds or 0
	self.lastSyncTime = os.clock()
	self.claimedRewards = data.claimedRewards or {}
	self.allClaimed = data.allClaimed or false

	-- Populate the rewards UI
	self:PopulateRewards()

	-- Update all reward states
	self:UpdateAllRewardStates()

	-- Update badge and button visibility
	self:UpdateBadgeVisibility()
	self:UpdateGiftsButtonVisibility()

	print("[PlaytimeUIComponent] Received init - totalSeconds:", self.syncedSeconds, "claimed:", #self.claimedRewards)
end
-- Called when server sends playtime update (new rewards available)
function PlaytimeUIComponent:OnPlaytimeUpdate(data)
	if not data then return end

	-- Sync time from server
	if data.totalSeconds then
		self.syncedSeconds = data.totalSeconds
		self.lastSyncTime = os.clock()
	end

	-- Update all reward states (time display, availability)
	self:UpdateAllRewardStates()

	-- Show badge if new rewards available
	if data.newlyAvailableTiers and #data.newlyAvailableTiers > 0 then
		self:UpdateBadgeVisibility()
	end
end

-- Calculate current total seconds based on elapsed time since last sync
function PlaytimeUIComponent:GetCurrentTotalSeconds()
	local elapsed = os.clock() - self.lastSyncTime
	return self.syncedSeconds + math.floor(elapsed)
end

-- Called when a reward is successfully claimed
function PlaytimeUIComponent:OnRewardClaimed(data)
	if not data then return end

	local tier = data.tier
	self.allClaimed = data.allClaimed or false

	-- Add to claimed list
	if not table.find(self.claimedRewards, tier) then
		table.insert(self.claimedRewards, tier)
	end

	-- Update the specific reward item
	self:UpdateRewardItem(tier, "claimed")

	-- Play confetti
	self:PlayConfetti()

	-- Update badge visibility
	self:UpdateBadgeVisibility()

	-- Hide gifts button if all claimed
	self:UpdateGiftsButtonVisibility()

	-- Show notification
	local notificationComp = self.playerClient:GetComponent("Notification")
	if notificationComp and data.rewardData then
		notificationComp:ShowToast("Claimed: " .. data.rewardData.name, "success")
	end

	print("[PlaytimeUIComponent] Reward claimed - tier:", tier)
end

-- Populate rewards container with all 11 reward items
function PlaytimeUIComponent:PopulateRewards()
	if not self.rewardsContainer then
		warn("[PlaytimeUIComponent] RewardsContainer not found")
		return
	end

	-- Clear existing items (except layout constraints)
	for _, child in ipairs(self.rewardsContainer:GetChildren()) do
		if child:IsA("GuiButton") or child:IsA("Frame") then
			if child.Name ~= "UIGridLayout" and child.Name ~= "UIPadding" and child.Name ~= "UIListLayout" then
				child:Destroy()
			end
		end
	end

	self.rewardItems = {}

	-- Create reward items for each tier
	for tier = 1, TOTAL_REWARDS do
		local rewardData = REWARDS[tier]
		local template = (tier == 11) and EleventhRewardTemplate or RewardItemTemplate
		local item = template:Clone()
		item.Name = "Reward_" .. tier
		item.LayoutOrder = tier

		-- Set reward icon (only override if not money - money keeps template image)
		local imageLabel = item:FindFirstChild("ImageLabel")
		if imageLabel then
			local customImage = self:GetRewardImage(rewardData)
			if customImage then
				imageLabel.Image = customImage
			end
			-- Money rewards keep the template's coin image
		end

		-- Set reward name (simplified for money)
		local titleLabel = item:FindFirstChild("TitleLabel")
		if titleLabel then
			titleLabel.Text = self:GetRewardDisplayName(rewardData)
		end

		-- Connect click to claim
		local conn = item.Activated:Connect(function()
			self:OnRewardItemClicked(tier)
		end)
		table.insert(self.connections, conn)

		item.Visible = true
		item.Parent = self.rewardsContainer
		self.rewardItems[tier] = item
	end

	print("[PlaytimeUIComponent] Populated", TOTAL_REWARDS, "reward items")
end

-- Get image ID for a reward (only for bots and cubes - money uses template image)
function PlaytimeUIComponent:GetRewardImage(rewardData)
	if rewardData.type == "bot" then
		local botInfo = BotData.GetById(rewardData.itemId)
		if botInfo then
			return botInfo.imageId
		end
	elseif rewardData.type == "cube" then
		local cubeInfo = CubeData.GetById(rewardData.itemId)
		if cubeInfo then
			return cubeInfo.imageId
		end
	end
	return nil -- Return nil for money to keep template image
end

-- Get display name for a reward (simplified for money, remove "Bot"/"Cube" from names)
function PlaytimeUIComponent:GetRewardDisplayName(rewardData)
	if rewardData.type == "money" then
		-- Just show the formatted number, no "Data" text
		return self:FormatNumber(rewardData.amount)
	elseif rewardData.type == "bot" then
		-- Remove " Bot" suffix from bot names
		return rewardData.name:gsub(" Bot$", "")
	elseif rewardData.type == "cube" then
		-- Remove "Cube" and add " C." suffix (e.g., "ByteCube" -> "Byte C.")
		return rewardData.name:gsub("Cube$", "") .. " C."
	end
	return rewardData.name
end

-- Format number with commas
function PlaytimeUIComponent:FormatNumber(num)
	local formatted = tostring(num)
	local k
	while true do
		formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1,%2')
		if k == 0 then break end
	end
	return formatted
end

-- Update all reward item states
function PlaytimeUIComponent:UpdateAllRewardStates()
	for tier = 1, TOTAL_REWARDS do
		local status = self:GetRewardStatus(tier)
		self:UpdateRewardItem(tier, status)
	end
end

-- Get status for a tier: "locked", "available", or "claimed"
function PlaytimeUIComponent:GetRewardStatus(tier)
	if table.find(self.claimedRewards, tier) then
		return "claimed"
	end

	local rewardData = REWARDS[tier]
	local currentSeconds = self:GetCurrentTotalSeconds()
	if currentSeconds >= rewardData.time then
		return "available"
	end

	return "locked"
end

-- Update a single reward item's appearance
function PlaytimeUIComponent:UpdateRewardItem(tier, status)
	local item = self.rewardItems[tier]
	if not item then return end

	local rewardData = REWARDS[tier]
	local claimStatusLabel = item:FindFirstChild("ClaimStatusLabel")
	local uiGradient = item:FindFirstChild("UIGradient")
	local uiStroke = item:FindFirstChild("UIStroke")

	if claimStatusLabel then
		if status == "claimed" then
			claimStatusLabel.Text = "✓"
			claimStatusLabel.BackgroundColor3 = Color3.fromRGB(100, 100, 100)
			claimStatusLabel.BackgroundTransparency = 0
			claimStatusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		elseif status == "available" then
			claimStatusLabel.Text = "CLAIM"
			claimStatusLabel.BackgroundColor3 = Color3.fromRGB(76, 200, 76)
			claimStatusLabel.BackgroundTransparency = 0
			claimStatusLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		else -- locked
			local remaining = rewardData.time - self:GetCurrentTotalSeconds()
			claimStatusLabel.Text = self:FormatTime(remaining)
			claimStatusLabel.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
			claimStatusLabel.BackgroundTransparency = 0
			-- Keep template's default yellow text color for timer
		end
	end

	-- Keep UIStroke black, only adjust transparency based on status
	if uiStroke then
		if status == "claimed" then
			uiStroke.Transparency = 0.5
		else
			uiStroke.Transparency = 0
		end
	end

	-- Dim claimed items
	local imageLabel = item:FindFirstChild("ImageLabel")
	if imageLabel then
		if status == "claimed" then
			imageLabel.ImageTransparency = 0.5
		else
			imageLabel.ImageTransparency = 0
		end
	end
end

-- Format seconds into MM:SS
function PlaytimeUIComponent:FormatTime(seconds)
	if seconds <= 0 then
		return "0:00"
	end

	local mins = math.floor(seconds / 60)
	local secs = seconds % 60
	return string.format("%d:%02d", mins, secs)
end

-- Handle reward item click
function PlaytimeUIComponent:OnRewardItemClicked(tier)
	local status = self:GetRewardStatus(tier)

	if status ~= "available" then
		-- Not available, do nothing (or could show a message)
		return
	end

	-- Send claim request to server
	RemoteService:FireServer(RemoteDefinitions.Events.CLAIM_PLAYTIME_REWARD, {
		tier = tier
	})

	print("[PlaytimeUIComponent] Claim request sent for tier:", tier)
end

-- Toggle frame open/close
function PlaytimeUIComponent:ToggleFrame()
	if self.isAnimating then return end

	if self.isOpen then
		self:CloseFrame()
	else
		self:OpenFrame()
	end
end

-- Open the rewards frame
function PlaytimeUIComponent:OpenFrame()
	if self.isAnimating or self.isOpen then return end
	if not self.rewardsFrame then return end

	self.isAnimating = true
	self.isOpen = true

	-- Enable blur
	if self.blur then
		self.blur.Enabled = true
	end

	-- Hide TopBar
	if self.topBar then
		local tween = TweenService:Create(self.topBar, TWEEN_OPEN, {
			Position = TOPBAR_HIDDEN_POS
		})
		tween:Play()
	end

	-- Hide HotBar
	if self.hotBar then
		local tween = TweenService:Create(self.hotBar, TWEEN_OPEN, {
			Position = HOTBAR_HIDDEN_POS
		})
		tween:Play()
	end

	-- Scale in the frame and move to target position
	self.rewardsFrame.Size = UDim2.new(0, 0, 0, 0)
	self.rewardsFrame.Visible = true

	local tween = TweenService:Create(self.rewardsFrame, TWEEN_OPEN, {
		Size = self.originalSize,
		Position = REWARDS_FRAME_POS
	})
	tween:Play()
	tween.Completed:Connect(function()
		self.isAnimating = false
	end)

	-- Stop wiggle while open
	self:StopWiggleAnimation()

	-- Start timer update loop to tick down remaining times
	self:StartTimerLoop()

	print("[PlaytimeUIComponent] Frame opened")
end

-- Close the rewards frame
function PlaytimeUIComponent:CloseFrame()
	if self.isAnimating or not self.isOpen then return end
	if not self.rewardsFrame then return end

	self.isAnimating = true
	self.isOpen = false

	-- Stop timer update loop
	self:StopTimerLoop()

	-- Scale out the frame
	local tween = TweenService:Create(self.rewardsFrame, TWEEN_CLOSE, {
		Size = UDim2.new(0, 0, 0, 0)
	})
	tween:Play()
	tween.Completed:Connect(function()
		self.rewardsFrame.Visible = false
		self.rewardsFrame.Size = self.originalSize
	end)

	-- Show TopBar
	if self.topBar then
		local topTween = TweenService:Create(self.topBar, TWEEN_OPEN, {
			Position = TOPBAR_VISIBLE_POS
		})
		topTween:Play()
		topTween.Completed:Connect(function()
			self.isAnimating = false
		end)
	else
		self.isAnimating = false
	end

	-- Show HotBar
	if self.hotBar then
		local hotTween = TweenService:Create(self.hotBar, TWEEN_OPEN, {
			Position = HOTBAR_VISIBLE_POS
		})
		hotTween:Play()
	end

	-- Disable blur
	if self.blur then
		self.blur.Enabled = false
	end

	-- Resume wiggle if rewards available
	self:UpdateBadgeVisibility()

	print("[PlaytimeUIComponent] Frame closed")
end

-- Start timer loop to update remaining times while frame is open
function PlaytimeUIComponent:StartTimerLoop()
	-- Stop any existing timer
	self:StopTimerLoop()

	self.timerThread = task.spawn(function()
		while self.isOpen do
			task.wait(1)
			-- Refresh all reward displays (time is calculated dynamically)
			self:UpdateAllRewardStates()
		end
	end)
end

-- Stop the timer update loop
function PlaytimeUIComponent:StopTimerLoop()
	if self.timerThread then
		task.cancel(self.timerThread)
		self.timerThread = nil
	end
end
-- Check if there are any unclaimed available rewards
function PlaytimeUIComponent:HasUnclaimedAvailable()
	for tier = 1, TOTAL_REWARDS do
		if self:GetRewardStatus(tier) == "available" then
			return true
		end
	end
	return false
end

-- Update badge visibility and wiggle animation
function PlaytimeUIComponent:UpdateBadgeVisibility()
	if not self.notificationBadge then return end

	local hasUnclaimed = self:HasUnclaimedAvailable()

	self.notificationBadge.Visible = hasUnclaimed

	if hasUnclaimed and not self.isOpen then
		self:StartWiggleAnimation()
	else
		self:StopWiggleAnimation()
	end
end

-- Update gifts button visibility (hide when all claimed)
function PlaytimeUIComponent:UpdateGiftsButtonVisibility()
	if not self.giftsButton then return end

	if self.allClaimed then
		self.giftsButton.Visible = false
		self:StopWiggleAnimation()
	else
		self.giftsButton.Visible = true
	end
end

-- Start wiggle animation on gifts button and badge pop
function PlaytimeUIComponent:StartWiggleAnimation()
	if self.wiggleTween then return end -- Already wiggling
	if not self.giftsButton then return end

	-- Wiggle the button (rotation)
	self.wiggleTween = TweenService:Create(self.giftsButton, WIGGLE_TWEEN, {
		Rotation = 8
	})
	self.wiggleTween:Play()

	-- Pop the notification badge up and down
	if self.notificationBadge and self.originalBadgePosition then
		local popPosition = UDim2.new(
			self.originalBadgePosition.X.Scale,
			self.originalBadgePosition.X.Offset,
			self.originalBadgePosition.Y.Scale - BADGE_POP_OFFSET,
			self.originalBadgePosition.Y.Offset
		)
		self.badgePopTween = TweenService:Create(self.notificationBadge, WIGGLE_TWEEN, {
			Position = popPosition
		})
		self.badgePopTween:Play()
	end
end

-- Stop wiggle animation
function PlaytimeUIComponent:StopWiggleAnimation()
	if self.wiggleTween then
		self.wiggleTween:Cancel()
		self.wiggleTween = nil
	end

	if self.badgePopTween then
		self.badgePopTween:Cancel()
		self.badgePopTween = nil
	end

	if self.giftsButton then
		self.giftsButton.Rotation = 0
	end

	if self.notificationBadge and self.originalBadgePosition then
		self.notificationBadge.Position = self.originalBadgePosition
	end
end

-- Play confetti celebration effect
function PlaytimeUIComponent:PlayConfetti()
	if not self.confettiContainer then return end

	local numPieces = math.random(50, 80)

	for i = 1, numPieces do
		task.spawn(function()
			local piece = ConfettiPieceTemplate:Clone()
			piece.BackgroundColor3 = CONFETTI_COLORS[math.random(1, #CONFETTI_COLORS)]
			piece.Visible = true

			-- Start from center of rewards frame
			local startX = 0.5
			local startY = 0.4 -- Match REWARDS_FRAME_POS
			piece.Position = UDim2.new(startX, 0, startY, 0)
			piece.Parent = self.confettiContainer

			-- Random end position (spread outward)
			local angle = math.random() * math.pi * 2
			local distance = math.random(30, 60) / 100
			local endX = startX + math.cos(angle) * distance
			local endY = startY + math.sin(angle) * distance + 0.3 -- Gravity effect

			-- Random rotation
			local endRotation = math.random(-360, 360)

			-- Animate outward
			local moveTween = TweenService:Create(piece, TweenInfo.new(
				math.random(80, 120) / 100, -- 0.8-1.2 seconds
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out
			), {
				Position = UDim2.new(endX, 0, endY, 0),
				Rotation = endRotation,
			})
			moveTween:Play()

			-- Fade out
			task.delay(0.6, function()
				local fadeTween = TweenService:Create(piece, TweenInfo.new(0.4), {
					BackgroundTransparency = 1
				})
				fadeTween:Play()
				fadeTween.Completed:Connect(function()
					piece:Destroy()
				end)
			end)
		end)
	end
end

function PlaytimeUIComponent:Cleanup()
	-- Stop animations and timer
	self:StopWiggleAnimation()
	self:StopTimerLoop()

	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	-- Reset state
	self.rewardItems = {}
	self.isOpen = false
	self.isAnimating = false

	-- Hide UI elements
	if self.rewardsFrame then
		self.rewardsFrame.Visible = false
	end

	if self.blur then
		self.blur.Enabled = false
	end

	print("[PlaytimeUIComponent] Cleaned up")
end

return PlaytimeUIComponent
