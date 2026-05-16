-- ReplicatedStorage/Modules/LocalComponents/NotificationComponent.lua
-- Handles toast notifications and popup displays

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local MoneyFormatter = require(ReplicatedStorage.Shared.MoneyFormatter)

local NotificationComponent = {}
NotificationComponent.__index = NotificationComponent

-- Singleton instance (for access from other scripts like StealBot)
local _instance = nil

-- Constants
local MAX_TOASTS = 4
local DEFAULT_DURATION = 1.5 -- seconds before fade starts (only for top toast)
local FADE_IN_TIME = 0.2
local FADE_OUT_TIME = 0.5
local BACKGROUND_TRANSPARENCY = 0

-- Toast type colors (applied to background)
local TOAST_COLORS = {
	success = Color3.fromRGB(34, 197, 94),   -- Green
	error = Color3.fromRGB(239, 68, 68),     -- Red
	info = Color3.fromRGB(180, 180, 180),    -- Light gray
	warning = Color3.fromRGB(245, 158, 11),  -- Orange
}

function NotificationComponent.new(playerClient)
	local self = setmetatable({}, NotificationComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- UI references
	self.toastContainer = nil
	self.toastTemplate = nil
	self.popupFrame = nil
	self.popupContentFrame = nil
	self.popupTitleLabel = nil
	self.popupMessageLabel = nil

	-- Toast state (queue-based)
	self.toastQueue = {}         -- Ordered array: [1] = oldest (top), [n] = newest (bottom)
	self.toastIdCounter = 0
	self.persistentToasts = {}   -- Table of persistent toasts keyed by slot name
	self.defenderToastId = nil   -- Persistent toast for when being raided (convenience ref)
	self.defenderReminderThread = nil -- Thread for bat reminder
	
	-- Initialization state
	self.initialized = false

	self:Initialize()
	
	-- Store singleton instance for access from other scripts
	_instance = self
	
	return self
end

-- Static method to get the singleton instance (for use by StealBot, etc.)
function NotificationComponent.GetInstance()
	return _instance
end

function NotificationComponent:Initialize()
	print("[NotificationComponent] Starting initialization...")
	
	-- Cache UI references with error handling
	local playerGui = self.player:WaitForChild("PlayerGui", 10)
	if not playerGui then
		warn("[NotificationComponent] PlayerGui not found!")
		return
	end
	
	local mainGUI = playerGui:WaitForChild("MainGUI", 10)
	if not mainGUI then
		warn("[NotificationComponent] MainGUI not found!")
		return
	end

	self.toastContainer = mainGUI:WaitForChild("ToastContainer", 5)
	if not self.toastContainer then
		warn("[NotificationComponent] ToastContainer not found!")
		return
	end
	print("[NotificationComponent] ToastContainer found:", self.toastContainer:GetFullName())
	
	local uiFolder = ReplicatedStorage:WaitForChild("UI", 5)
	if not uiFolder then
		warn("[NotificationComponent] UI folder not found in ReplicatedStorage!")
		return
	end
	
	self.toastTemplate = uiFolder:WaitForChild("ToastTemplate", 5)
	if not self.toastTemplate then
		warn("[NotificationComponent] ToastTemplate not found!")
		return
	end
	print("[NotificationComponent] ToastTemplate found:", self.toastTemplate:GetFullName())
	
	self.popupFrame = mainGUI:WaitForChild("PopupFrame", 5)
	if not self.popupFrame then
		warn("[NotificationComponent] PopupFrame not found!")
		return
	end
	
	self.popupContentFrame = self.popupFrame:WaitForChild("ContentFrame", 5)
	if not self.popupContentFrame then
		warn("[NotificationComponent] ContentFrame not found!")
		return
	end
	
	self.popupTitleLabel = self.popupContentFrame:WaitForChild("TitleLabel", 5)
	self.popupMessageLabel = self.popupContentFrame:WaitForChild("MessageLabel", 5)

	-- Ensure popup starts hidden
	self.popupFrame.Visible = false

	-- Connect popup dismiss (click anywhere)
	local popupConnection = self.popupFrame.MouseButton1Click:Connect(function()
		self:HidePopup()
	end)
	table.insert(self.connections, popupConnection)

	-- Listen for remote events
	self:SetupEventListeners()
	
	self.initialized = true
	print("[NotificationComponent] Initialized successfully!")
end

function NotificationComponent:SetupEventListeners()
	-- Offline progress popup
	local offlineConn = RemoteService:Connect(RemoteDefinitions.Events.OFFLINE_PROGRESS, function(data)
		print("[NotificationComponent] Received OFFLINE_PROGRESS event:", data)
		if data and data.dataGenerated and data.dataGenerated > 0 then
			local formattedAmount = MoneyFormatter.FormatNoPrefix(data.dataGenerated)
			local message = 'Your bots generated <font color="#22C55E">' .. formattedAmount .. '</font> data!'
			self:ShowPopup({
				title = "Welcome Back!",
				message = message
			})
		end
	end)
	if offlineConn then
		table.insert(self.connections, offlineConn)
		print("[NotificationComponent] Connected to OFFLINE_PROGRESS event")
	end

	-- Items returned to inventory (base changed on rejoin)
	local itemsReturnedConn = RemoteService:Connect(RemoteDefinitions.Events.ITEMS_RETURNED, function(data)
		if data and data.count and data.count > 0 then
			local message = data.count .. " item" .. (data.count > 1 and "s" or "") .. " returned to inventory"
			self:ShowToast(message, "info")
		end
	end)
	if itemsReturnedConn then
		table.insert(self.connections, itemsReturnedConn)
	end

	-- Raid alert (defender is being raided)
	local raidAlertConn = RemoteService:Connect(RemoteDefinitions.Events.RAID_ALERT, function(data)
		print("[NotificationComponent] Received RAID_ALERT event:", data)
		if not data then return end
		
		-- Show persistent toast for defender
		if self.defenderToastId then
			self:HideToast(self.defenderToastId, true)
		end
		self.defenderToastId = self:ShowToast("Under attack! -0", "error", { persistent = true, slot = "defender" })
		
		-- Cancel existing reminder thread if any
		if self.defenderReminderThread then
			task.cancel(self.defenderReminderThread)
			self.defenderReminderThread = nil
		end
		
		-- Start reminder loop to use bat
		self.defenderReminderThread = task.spawn(function()
			while self.defenderToastId do
				task.wait(5)
				if self.defenderToastId then
					self:ShowToast("Use your bat to fling them away!", "warning")
				end
			end
		end)
	end)
	if raidAlertConn then
		table.insert(self.connections, raidAlertConn)
		print("[NotificationComponent] Connected to RAID_ALERT event")
	end

	-- Steal update (for defender's real-time loss display)
	local stealUpdateConn = RemoteService:Connect(RemoteDefinitions.Events.STEAL_UPDATE, function(data)
		if not data or not data.isDefender then return end
		
		-- Update defender's persistent toast with current loss
		if self.defenderToastId then
			local formattedAmount = MoneyFormatter.FormatNoPrefix(data.totalLost or 0)
			self:UpdateToast(self.defenderToastId, "Under attack! -" .. formattedAmount)
		end
	end)
	if stealUpdateConn then
		table.insert(self.connections, stealUpdateConn)
		print("[NotificationComponent] Connected to STEAL_UPDATE event")
	end

	-- Steal connection broken (attacker and defender notifications)
	local stealConn = RemoteService:Connect(RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, function(data)
		print("[NotificationComponent] Received STEAL_CONNECTION_BROKEN event:", data)
		if not data then return end

		if data.isDefender then
			-- Cancel the bat reminder thread
			if self.defenderReminderThread then
				task.cancel(self.defenderReminderThread)
				self.defenderReminderThread = nil
			end
			
			-- Hide the persistent "Under attack" toast
			if self.defenderToastId then
				self:HideToast(self.defenderToastId, true)
				self.defenderToastId = nil
			end
			
			-- Show final loss notification
			if data.totalLost and data.totalLost > 0 then
				local formattedAmount = MoneyFormatter.FormatNoPrefix(data.totalLost)
				self:ShowToast("Lost " .. formattedAmount .. " data to " .. (data.attackerName or "someone"), "error")
			end
		else
			-- Attacker stole data
			if data.totalStolen and data.totalStolen > 0 then
				local formattedAmount = MoneyFormatter.FormatNoPrefix(data.totalStolen)
				self:ShowToast("Stole " .. formattedAmount .. " data!", "success")
			end
		end
	end)
	if stealConn then
		table.insert(self.connections, stealConn)
		print("[NotificationComponent] Connected to STEAL_CONNECTION_BROKEN event")
	end
end

--------------------------------------------------
-- TOAST METHODS (Queue-based)
--------------------------------------------------

-- Helper: Find toast in queue by ID
function NotificationComponent:FindToastIndex(toastId)
	for i, toastData in ipairs(self.toastQueue) do
		if toastData.id == toastId then
			return i
		end
	end
	return nil
end

-- Helper: Get toast data by ID
function NotificationComponent:GetToastData(toastId)
	local index = self:FindToastIndex(toastId)
	if index then
		return self.toastQueue[index]
	end
	return nil
end

-- Called when a toast's timer expires
function NotificationComponent:OnToastTimerExpired(toastId)
	local index = self:FindToastIndex(toastId)
	if not index then return end
	
	local toastData = self.toastQueue[index]
	if not toastData or toastData.fading then return end
	
	-- Mark as expired (ready to fade)
	toastData.expired = true
	
	-- Check if this toast should fade now
	if index == 1 then
		-- Top toast, fade immediately
		self:FadeOutToast(toastId)
	else
		-- Not at top - check if top toast is persistent
		local topToast = self.toastQueue[1]
		if topToast and topToast.persistent then
			-- Top toast is persistent, fade this toast anyway so it doesn't get stuck
			self:FadeOutToast(toastId)
		end
		-- Otherwise, it will fade when it becomes the top
	end
end

-- Check if the new top toast should fade (called after removing a toast)
function NotificationComponent:ProcessNextToast()
	if #self.toastQueue == 0 then return end
	
	local topToast = self.toastQueue[1]
	if topToast and topToast.expired and not topToast.fading then
		self:FadeOutToast(topToast.id)
	end
end

-- Fade out a specific toast
function NotificationComponent:FadeOutToast(toastId)
	local index = self:FindToastIndex(toastId)
	if not index then return end
	
	local toastData = self.toastQueue[index]
	if not toastData or toastData.fading then return end
	
	-- Mark as fading
	toastData.fading = true
	
	local frame = toastData.frame
	local frame = toastData.frame
	if not frame or not frame.Parent then
		-- Frame already gone, just remove from queue
		table.remove(self.toastQueue, index)
		-- Clear persistent slot if applicable
		if toastData.persistent and toastData.slot then
			self.persistentToasts[toastData.slot] = nil
		end
		self:ProcessNextToast()
		return
	end
	
	-- Fade out animation (background + text + stroke)
	local messageLabel = frame:FindFirstChild("MessageLabel")
	local uiStroke = frame:FindFirstChild("UIStroke")
	
	local fadeOutInfo = TweenInfo.new(FADE_OUT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	
	-- Fade background
	local bgTween = TweenService:Create(frame, fadeOutInfo, { BackgroundTransparency = 1 })
	bgTween:Play()
	
	-- Fade text and its stroke
	if messageLabel then
		TweenService:Create(messageLabel, fadeOutInfo, { TextTransparency = 1 }):Play()
		local textStroke = messageLabel:FindFirstChild("UIStroke")
		if textStroke then
			TweenService:Create(textStroke, fadeOutInfo, { Transparency = 1 }):Play()
		end
	end
	
	-- Fade frame stroke
	if uiStroke then
		TweenService:Create(uiStroke, fadeOutInfo, { Transparency = 1 }):Play()
	end
	
	-- After fade completes, destroy and process next
	bgTween.Completed:Once(function()
		if frame and frame.Parent then
			frame:Destroy()
		end
		-- Remove from queue
		local idx = self:FindToastIndex(toastId)
		if idx then
			table.remove(self.toastQueue, idx)
		end
		-- Clear persistent slot if applicable
		if toastData.persistent and toastData.slot then
			self.persistentToasts[toastData.slot] = nil
		end
		-- Process next toast
		self:ProcessNextToast()
	end)
end

-- Show a toast notification
-- @param message: string - The message to display
-- @param toastType: string - "success", "error", "info", or "warning"
-- @param options: table (optional) - { persistent = false, duration = 1.5 }
-- @return toastId: number - ID to reference this toast later
function NotificationComponent:ShowToast(message, toastType, options)
	print("[NotificationComponent] ShowToast called:", message, toastType)
	
	-- Check if initialized
	if not self.initialized then
		warn("[NotificationComponent] Not initialized, cannot show toast")
		return nil
	end
	
	if not self.toastContainer then
		warn("[NotificationComponent] ToastContainer is nil!")
		return nil
	end
	
	if not self.toastTemplate then
		warn("[NotificationComponent] ToastTemplate is nil!")
		return nil
	end
	
	options = options or {}
	local persistent = options.persistent or false
	local duration = options.duration or DEFAULT_DURATION
	local slot = options.slot or "default" -- Slot name for persistent toasts

	-- Get background color based on type
	local bgColor = TOAST_COLORS[toastType] or TOAST_COLORS.info

	-- If persistent toast requested and one exists in this slot, replace it
	if persistent and self.persistentToasts[slot] then
		self:HideToast(self.persistentToasts[slot], true)
	end

	-- Check if we're at the limit - if so, force fade the top toast
	if #self.toastQueue >= MAX_TOASTS then
		-- Find oldest non-persistent, non-fading toast and start fading it
		for i, td in ipairs(self.toastQueue) do
			if not td.persistent and not td.fading then
				self:FadeOutToast(td.id)
				break
			end
		end
	end

	-- Generate new ID
	self.toastIdCounter = self.toastIdCounter + 1
	local toastId = self.toastIdCounter

	-- Clone template
	local toastFrame = self.toastTemplate:Clone()
	toastFrame.Name = "Toast_" .. toastId
	toastFrame.LayoutOrder = toastId
	toastFrame.Visible = true
	toastFrame.Parent = self.toastContainer
	
	print("[NotificationComponent] Toast created:", toastFrame:GetFullName())

	-- Set message (white text) and background color
	local messageLabel = toastFrame:FindFirstChild("MessageLabel")
	if messageLabel then
		messageLabel.Text = message
		messageLabel.TextColor3 = Color3.new(1, 1, 1) -- White text
		messageLabel.Visible = true
		print("[NotificationComponent] MessageLabel updated:", message)
	else
		warn("[NotificationComponent] MessageLabel not found in toast!")
	end

	-- Set background color and fixed transparency
	toastFrame.BackgroundColor3 = bgColor
	toastFrame.BackgroundTransparency = BACKGROUND_TRANSPARENCY
	
	-- Start text/stroke transparent for fade in
	if messageLabel then
		messageLabel.TextTransparency = 1
		local textStroke = messageLabel:FindFirstChild("UIStroke")
		if textStroke then
			textStroke.Transparency = 1
		end
	end
	local uiStroke = toastFrame:FindFirstChild("UIStroke")
	if uiStroke then
		uiStroke.Transparency = 1
	end

	-- Fade in (background + text + stroke)
	local fadeInInfo = TweenInfo.new(FADE_IN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(toastFrame, fadeInInfo, { BackgroundTransparency = BACKGROUND_TRANSPARENCY }):Play()
	if messageLabel then
		TweenService:Create(messageLabel, fadeInInfo, { TextTransparency = 0 }):Play()
		local textStroke = messageLabel:FindFirstChild("UIStroke")
		if textStroke then
			TweenService:Create(textStroke, fadeInInfo, { Transparency = 0 }):Play()
		end
	end
	if uiStroke then
		TweenService:Create(uiStroke, fadeInInfo, { Transparency = 0.7 }):Play()
	end

	-- Create toast data and add to queue
	local toastData = {
		id = toastId,
		frame = toastFrame,
		persistent = persistent,
		slot = slot, -- Track which slot this toast belongs to
		expired = false,
		fading = false,
	}
	table.insert(self.toastQueue, toastData)

	-- Track persistent toast by slot
	if persistent then
		self.persistentToasts[slot] = toastId
	else
		-- Start this toast's timer immediately
		task.delay(duration, function()
			self:OnToastTimerExpired(toastId)
		end)
	end

	return toastId
end

-- Update an existing toast's text
-- @param toastId: number - The toast ID returned from ShowToast
-- @param newMessage: string - The new message to display
function NotificationComponent:UpdateToast(toastId, newMessage)
	local toastData = self:GetToastData(toastId)
	if not toastData or not toastData.frame then return end

	local messageLabel = toastData.frame:FindFirstChild("MessageLabel")
	if messageLabel then
		messageLabel.Text = newMessage
	end
end

-- Hide a specific toast (for manual dismissal, persistent toasts, etc.)
-- @param toastId: number - The toast ID to hide
-- @param instant: boolean (optional) - If true, skip fade animation
function NotificationComponent:HideToast(toastId, instant)
	local index = self:FindToastIndex(toastId)
	if not index then return end
	
	local toastData = self.toastQueue[index]
	if not toastData or not toastData.frame then return end

	-- Clear persistent slot if applicable
	if toastData.persistent and toastData.slot then
		self.persistentToasts[toastData.slot] = nil
	end

	-- Remove from queue
	table.remove(self.toastQueue, index)

	local frame = toastData.frame

	-- Instant removal
	if instant then
		if frame and frame.Parent then
			frame:Destroy()
		end
		-- Check if next toast should fade
		self:ProcessNextToast()
		return
	end

	-- Fade out animation (background + text + stroke)
	local messageLabel = frame:FindFirstChild("MessageLabel")
	local uiStroke = frame:FindFirstChild("UIStroke")

	local fadeOutInfo = TweenInfo.new(FADE_OUT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	
	-- Fade background
	local bgTween = TweenService:Create(frame, fadeOutInfo, { BackgroundTransparency = 1 })
	bgTween:Play()
	
	if messageLabel then
		TweenService:Create(messageLabel, fadeOutInfo, { TextTransparency = 1 }):Play()
		local textStroke = messageLabel:FindFirstChild("UIStroke")
		if textStroke then
			TweenService:Create(textStroke, fadeOutInfo, { Transparency = 1 }):Play()
		end
	end
	if uiStroke then
		TweenService:Create(uiStroke, fadeOutInfo, { Transparency = 1 }):Play()
	end

	-- Destroy after fade completes
	bgTween.Completed:Once(function()
		if frame and frame.Parent then
			frame:Destroy()
		end
		self:ProcessNextToast()
	end)
end

-- Hide all toasts
function NotificationComponent:HideAllToasts()
	-- Destroy all frames
	for _, toastData in ipairs(self.toastQueue) do
		if toastData.frame and toastData.frame.Parent then
			toastData.frame:Destroy()
		end
	end
	
	-- Clear queue and persistent toasts
	self.toastQueue = {}
	self.persistentToasts = {}
end

--------------------------------------------------
-- POPUP METHODS
--------------------------------------------------

-- Show a popup (for offline progress, etc.)
-- @param config: table - { title: string, message: string }
function NotificationComponent:ShowPopup(config)
	print("[NotificationComponent] ShowPopup called:", config)
	
	if not config then return end
	
	if not self.popupFrame then
		warn("[NotificationComponent] PopupFrame is nil!")
		return
	end

	if self.popupTitleLabel then
		self.popupTitleLabel.Text = config.title or ""
	end
	if self.popupMessageLabel then
		self.popupMessageLabel.Text = config.message or ""
	end
	self.popupFrame.Visible = true
	print("[NotificationComponent] Popup shown")
end

-- Hide the popup
function NotificationComponent:HidePopup()
	if self.popupFrame then
		self.popupFrame.Visible = false
	end
end

--------------------------------------------------
-- BACKWARDS COMPATIBILITY
--------------------------------------------------

-- Legacy method for ShopComponent compatibility
-- @param message: string - The message to display
-- @param success: boolean - Whether this is a success or error notification
function NotificationComponent:ShowNotification(message, success)
	print("[NotificationComponent] ShowNotification called (legacy):", message, success)
	local toastType = success and "success" or "error"
	self:ShowToast(message, toastType)
end

--------------------------------------------------
-- CLEANUP
--------------------------------------------------

function NotificationComponent:Cleanup()
	-- Hide all toasts
	self:HideAllToasts()

	-- Hide popup
	self:HidePopup()
	
	-- Cancel defender reminder thread if running
	if self.defenderReminderThread then
		task.cancel(self.defenderReminderThread)
		self.defenderReminderThread = nil
	end

	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	print("[NotificationComponent] Cleaned up")
end

return NotificationComponent
