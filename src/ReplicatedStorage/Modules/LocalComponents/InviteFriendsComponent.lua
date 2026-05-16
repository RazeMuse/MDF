-- ReplicatedStorage/Modules/LocalComponents/InviteFriendsComponent.lua
-- Handles invite friends TopBar button and bonus display

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local Icon = require(ReplicatedStorage.TopbarPlus.Icon)

local InviteFriendsComponent = {}
InviteFriendsComponent.__index = InviteFriendsComponent

function InviteFriendsComponent.new(playerClient)
	local self = setmetatable({}, InviteFriendsComponent)
	
	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}
	
	-- UI references
	self.bonusFrame = nil
	self.bonusLabel = nil
	self.topbarIcon = nil
	
	-- State
	self.currentBonusPercent = 0
	self.friendCount = 0
	self.canInvite = false
	
	print("[InviteFriendsComponent] Creating component for:", self.player.Name)
	self:Initialize()
	return self
end

function InviteFriendsComponent:Initialize()
	print("[InviteFriendsComponent] Initializing...")
	
	-- Get UI references
	local playerGui = self.player:WaitForChild("PlayerGui")
	local mainGui = playerGui:WaitForChild("MainGUI")
	local lowerLeftFrame = mainGui:WaitForChild("LowerLeftFrame")
	self.bonusFrame = lowerLeftFrame:WaitForChild("BonusFrame")
	self.bonusLabel = self.bonusFrame:WaitForChild("TextLabel")
	
	print("[InviteFriendsComponent] UI references obtained - BonusFrame:", self.bonusFrame ~= nil)
	
	-- Create TopBar button
	self:CreateTopBarButton()
	
	-- Listen for bonus updates from server
	self:ConnectRemote(RemoteDefinitions.Events.FRIENDS_BONUS_UPDATE, function(data)
		print("[InviteFriendsComponent] Received FRIENDS_BONUS_UPDATE:", data.friendCount, "friends,", data.bonusPercent, "% bonus")
		self:OnBonusUpdate(data)
	end)
	
	print("[InviteFriendsComponent] Initialized successfully")
end

function InviteFriendsComponent:CreateTopBarButton()
	print("[InviteFriendsComponent] Creating TopBar button...")
	
	-- Check if invite prompts are supported on this platform
	local success, result = pcall(function()
		return SocialService:CanSendGameInviteAsync(self.player)
	end)
	
	if success then
		self.canInvite = result
		print("[InviteFriendsComponent] CanSendGameInviteAsync result:", result)
	else
		warn("[InviteFriendsComponent] CanSendGameInviteAsync failed:", result)
		self.canInvite = false
	end
	
	if not self.canInvite then
		print("[InviteFriendsComponent] Game invites not supported on this platform - button will show message")
	end
	
	-- Create TopBar icon using TopbarPlus
	self.topbarIcon = Icon.new()
		:setName("InviteIcon")
		:setImage("rbxassetid://11893826115")  -- Invite friends icon
		:setOrder(2)  -- After Inventory (order 1)
		:setAlignment("Right")
	
	-- Handle click - use "selected" event and immediately deselect (button behavior)
	self.topbarIcon:bindEvent("selected", function()
		print("[InviteFriendsComponent] INVITE button clicked")
		self:OnInviteButtonClicked()
		-- Deselect immediately (button behavior, not toggle)
		task.defer(function()
			if self.topbarIcon then
				self.topbarIcon:deselect()
			end
		end)
	end)
	
	print("[InviteFriendsComponent] TopBar button created")
end

function InviteFriendsComponent:OnInviteButtonClicked()
	print("[InviteFriendsComponent] Processing invite button click...")
	
	if not self.canInvite then
		print("[InviteFriendsComponent] Invites not available - showing notification")
		local notificationComp = self.playerClient:GetComponent("Notification")
		if notificationComp and notificationComp.ShowToast then
			notificationComp:ShowToast("Invites not available on this platform")
		end
		return
	end
	
	-- Attempt to open native invite prompt with custom options
	print("[InviteFriendsComponent] Opening native invite prompt...")
	local success, err = pcall(function()
		local inviteOptions = Instance.new("ExperienceInviteOptions")
		inviteOptions.PromptMessage = "Invite friends for +5% bonus each!"
		SocialService:PromptGameInvite(self.player, inviteOptions)
	end)
	
	if success then
		print("[InviteFriendsComponent] Invite prompt opened successfully")
	else
		warn("[InviteFriendsComponent] Failed to open invite prompt:", err)
		local notificationComp = self.playerClient:GetComponent("Notification")
		if notificationComp and notificationComp.ShowToast then
			notificationComp:ShowToast("Failed to open invite prompt")
		end
	end
end

function InviteFriendsComponent:OnBonusUpdate(data)
	local oldBonus = self.currentBonusPercent
	self.friendCount = data.friendCount or 0
	self.currentBonusPercent = data.bonusPercent or 0
	
	print("[InviteFriendsComponent] Bonus updated:", oldBonus, "% ->", self.currentBonusPercent, "%")
	
	self:UpdateBonusDisplay()
	
	-- Show toast notification for new friend (only if bonus increased)
	if self.currentBonusPercent > oldBonus then
		print("[InviteFriendsComponent] Bonus increased! Showing toast notification")
		local notificationComp = self.playerClient:GetComponent("Notification")
		if notificationComp and notificationComp.ShowToast then
			notificationComp:ShowToast("A friend joined! +5% bonus!")
		end
	end
end

function InviteFriendsComponent:UpdateBonusDisplay()
	if self.bonusLabel then
		if self.currentBonusPercent > 0 then
			-- Use RichText to make the percentage green when > 0
			self.bonusLabel.Text = string.format("Friends Bonus: <font color=\"#00FF00\">+%d%%</font>", self.currentBonusPercent)
			self.bonusFrame.Visible = true
			print("[InviteFriendsComponent] BonusFrame updated - Visible: true, Text:", self.bonusLabel.Text)
		else
			self.bonusLabel.Text = "Friends Bonus: 0%"
			-- Keep visible even at 0% so players know about the feature
			self.bonusFrame.Visible = true
			print("[InviteFriendsComponent] BonusFrame updated - Visible: true, Text:", self.bonusLabel.Text)
		end
	else
		warn("[InviteFriendsComponent] bonusLabel is nil, cannot update display")
	end
end

function InviteFriendsComponent:ConnectRemote(eventName, handler)
	local connection = RemoteService:Connect(eventName, handler)
	if connection then
		table.insert(self.connections, connection)
		print("[InviteFriendsComponent] Connected to remote event:", eventName)
	else
		warn("[InviteFriendsComponent] Failed to connect to remote event:", eventName)
	end
end

function InviteFriendsComponent:OnInitialDataSynced(data)
	print("[InviteFriendsComponent] OnInitialDataSynced called")
	
	-- Set initial bonus from synced data
	if data.invitedFriends then
		self.friendCount = #data.invitedFriends
		self.currentBonusPercent = self.friendCount * 5  -- 5% per friend
		print("[InviteFriendsComponent] Initial data:", self.friendCount, "friends,", self.currentBonusPercent, "% bonus")
		self:UpdateBonusDisplay()
	else
		print("[InviteFriendsComponent] No invitedFriends in initial data")
		self.friendCount = 0
		self.currentBonusPercent = 0
		self:UpdateBonusDisplay()
	end
end

function InviteFriendsComponent:OnProfileLoaded()
	print("[InviteFriendsComponent] OnProfileLoaded called")
	-- Bonus already set via OnInitialDataSynced
end

function InviteFriendsComponent:Cleanup()
	print("[InviteFriendsComponent] Cleanup called")
	
	-- Destroy TopBar icon
	if self.topbarIcon then
		self.topbarIcon:destroy()
		self.topbarIcon = nil
		print("[InviteFriendsComponent] TopBar icon destroyed")
	end
	
	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}
	print("[InviteFriendsComponent] Cleanup complete")
end

return InviteFriendsComponent
