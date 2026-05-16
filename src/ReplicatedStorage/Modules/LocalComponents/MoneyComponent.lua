-- ReplicatedStorage/Modules/LocalComponents/MoneyComponent.lua
-- Handles money display UI updates with animations

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local MoneyFormatter = require(ReplicatedStorage.Shared.MoneyFormatter)

-- Configuration
local NOTIFICATION_DURATION = 1 -- seconds before fully faded
local MAX_NOTIFICATIONS = 3
local COUNT_ANIMATION_DURATION = 0.5 -- seconds to count from old to new value
local GAIN_COLOR = Color3.fromRGB(62, 255, 89) -- Green
local LOSS_COLOR = Color3.fromRGB(255, 85, 85) -- Red

local MoneyComponent = {}
MoneyComponent.__index = MoneyComponent

function MoneyComponent.new(playerClient)
	local self = setmetatable({}, MoneyComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- State
	self.currentMoney = 0
	self.previousMoney = 0
	self.isAnimating = false
	self.activeNotifications = {} -- Track active notification labels

	-- UI references
	self.moneyLabel = nil
	self.notificationsFrame = nil
	self.notificationTemplate = nil

	self:Initialize()
	return self
end

function MoneyComponent:Initialize()
	-- Cache UI references
	local playerGui = self.player:WaitForChild("PlayerGui")
	local mainGUI = playerGui:WaitForChild("MainGUI")

	if mainGUI then
		local lowerLeftFrame = mainGUI:WaitForChild("LowerLeftFrame")
		if lowerLeftFrame then
			local moneyFrame = lowerLeftFrame:WaitForChild("MoneyFrame")
			if moneyFrame then
				self.moneyLabel = moneyFrame:WaitForChild("MoneyLabel")
				self.notificationsFrame = moneyFrame:WaitForChild("GainNotificationsFrame")
			end
		end
	end

	-- Get notification template
	local uiFolder = ReplicatedStorage:WaitForChild("UI")
	self.notificationTemplate = uiFolder:WaitForChild("MoneyNotificationTemplate")

	if not self.moneyLabel then
		warn("[MoneyComponent] MoneyLabel not found")
	end
	if not self.notificationsFrame then
		warn("[MoneyComponent] GainNotificationsFrame not found")
	end

	-- Listen for money updates (for ongoing changes after initial sync)
	local updateConn = RemoteService:Connect(RemoteDefinitions.Events.MONEY_UPDATE, function(newMoney)
		self:UpdateMoney(newMoney)
	end)
	table.insert(self.connections, updateConn)

	print("[MoneyComponent] Initialized")
end

-- Called by PlayerClient when SYNC_INITIAL_DATA is received
function MoneyComponent:OnInitialDataSynced(data)
	if data.money then
		-- On initial sync, set both values without animation
		self.previousMoney = data.money
		self.currentMoney = data.money
		if self.moneyLabel then
			self.moneyLabel.Text = MoneyFormatter.Format(data.money)
		end
	end
end

function MoneyComponent:UpdateMoney(newMoney)
	local oldMoney = self.currentMoney
	self.previousMoney = oldMoney
	self.currentMoney = newMoney

	local delta = newMoney - oldMoney

	-- Only animate if there's an actual change
	if delta ~= 0 then
		-- Spawn floating notification
		self:SpawnNotification(delta)

		-- Animate the main money label counting up/down
		self:AnimateMoneyLabel(oldMoney, newMoney)
	end
end

function MoneyComponent:GetMoney()
	return self.currentMoney
end

-- Animate the main money label from oldValue to newValue
function MoneyComponent:AnimateMoneyLabel(oldValue, newValue)
	if not self.moneyLabel then return end

	-- Cancel any existing animation
	if self.countTween then
		self.countTween:Cancel()
	end

	self.isAnimating = true

	-- Use a NumberValue to tween the displayed amount
	local numberValue = Instance.new("NumberValue")
	numberValue.Value = oldValue

	-- Update label text whenever the value changes
	local changedConn = numberValue.Changed:Connect(function(value)
		self.moneyLabel.Text = MoneyFormatter.Format(math.floor(value))
	end)

	-- Create and play the tween
	local tweenInfo = TweenInfo.new(
		COUNT_ANIMATION_DURATION,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)

	self.countTween = TweenService:Create(numberValue, tweenInfo, {Value = newValue})

	self.countTween.Completed:Connect(function()
		changedConn:Disconnect()
		numberValue:Destroy()
		self.isAnimating = false
		-- Ensure final value is exact
		self.moneyLabel.Text = MoneyFormatter.Format(newValue)
	end)

	self.countTween:Play()
end

-- Spawn a floating notification for money gain/loss
function MoneyComponent:SpawnNotification(delta)
	if not self.notificationsFrame or not self.notificationTemplate then return end

	-- Remove oldest notification if at max
	if #self.activeNotifications >= MAX_NOTIFICATIONS then
		local oldest = table.remove(self.activeNotifications, 1)
		if oldest and oldest.Parent then
			oldest:Destroy()
		end
	end

	-- Clone template
	local notification = self.notificationTemplate:Clone()

	-- Set text and color based on gain/loss
	if delta > 0 then
		notification.Text = "+" .. MoneyFormatter.Format(delta)
		notification.TextColor3 = GAIN_COLOR
		if notification:FindFirstChild("UIStroke") then
			notification.UIStroke.Color = Color3.fromRGB(0, 100, 0) -- Dark green stroke
		end
	else
		notification.Text = "-" .. MoneyFormatter.Format(math.abs(delta))
		notification.TextColor3 = LOSS_COLOR
		if notification:FindFirstChild("UIStroke") then
			notification.UIStroke.Color = Color3.fromRGB(100, 0, 0) -- Dark red stroke
		end
	end

	-- Set layout order so newest appears at bottom
	notification.LayoutOrder = tick() -- Use time for ordering

	-- Start invisible for fade-in animation
	notification.TextTransparency = 1

	-- Also start stroke invisible
	if notification:FindFirstChild("UIStroke") then
		notification.UIStroke.Transparency = 1
	end

	-- Parent to container
	notification.Parent = self.notificationsFrame

	-- Track this notification
	table.insert(self.activeNotifications, notification)

	-- Play entrance animation (fade in only)
	self:PlayEntranceAnimation(notification)
end

-- Play entrance animation for a notification (fade in only)
function MoneyComponent:PlayEntranceAnimation(notification)
	local entranceDuration = 0.15 -- Quick fade-in

	local tweenInfo = TweenInfo.new(
		entranceDuration,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)

	-- Fade in text
	local textTween = TweenService:Create(notification, tweenInfo, {
		TextTransparency = 0
	})

	-- Fade in stroke
	local strokeTween
	if notification:FindFirstChild("UIStroke") then
		strokeTween = TweenService:Create(notification.UIStroke, tweenInfo, {
			Transparency = 0
		})
	end

	-- After entrance completes, start the fade out
	textTween.Completed:Connect(function()
		self:FadeOutNotification(notification)
	end)

	textTween:Play()
	if strokeTween then
		strokeTween:Play()
	end
end

-- Fade out and destroy a notification over time
function MoneyComponent:FadeOutNotification(notification)
	local tweenInfo = TweenInfo.new(
		NOTIFICATION_DURATION,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.In
	)

	-- Tween the text transparency
	local textTween = TweenService:Create(notification, tweenInfo, {
		TextTransparency = 1
	})

	-- Also fade the stroke if it exists
	local strokeTween
	if notification:FindFirstChild("UIStroke") then
		strokeTween = TweenService:Create(notification.UIStroke, tweenInfo, {
			Transparency = 1
		})
	end

	textTween.Completed:Connect(function()
		-- Remove from tracking table
		for i, notif in ipairs(self.activeNotifications) do
			if notif == notification then
				table.remove(self.activeNotifications, i)
				break
			end
		end

		-- Destroy the notification
		if notification and notification.Parent then
			notification:Destroy()
		end
	end)

	textTween:Play()
	if strokeTween then
		strokeTween:Play()
	end
end

-- Play cost deduction animation (called externally when purchasing)
function MoneyComponent:PlayCostAnimation(cost)
	-- This is now handled automatically by UpdateMoney when delta is negative
	-- Keeping this method for backwards compatibility if called directly
	print("[MoneyComponent] PlayCostAnimation called with:", cost)
end

function MoneyComponent:Cleanup()
	-- Cancel any active tween
	if self.countTween then
		self.countTween:Cancel()
	end

	-- Destroy all active notifications
	for _, notification in ipairs(self.activeNotifications) do
		if notification and notification.Parent then
			notification:Destroy()
		end
	end
	self.activeNotifications = {}

	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	print("[MoneyComponent] Cleaned up")
end

return MoneyComponent
