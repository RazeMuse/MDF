-- ServerScriptService/Modules/Components/PlaytimeComponent.lua
-- Tracks player playtime and handles playtime reward claims
-- Rewards are based on cumulative playtime across sessions

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseComponent = require(script.Parent.BaseComponent)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local Constants = require(ReplicatedStorage.Shared.Constants)

local REWARDS = Constants.PlaytimeRewards
local TOTAL_REWARDS = #REWARDS

local PlaytimeComponent = setmetatable({}, BaseComponent)
PlaytimeComponent.__index = PlaytimeComponent

function PlaytimeComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, PlaytimeComponent)

	self.componentName = "PlaytimeComponent"
	self.trackingActive = false
	self.lastNotifiedTiers = {} -- Track which tiers we've already notified about

	self:Initialize()

	return self
end

function PlaytimeComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Listen for profile loaded event
	local connection = GameEvents.ProfileLoaded.Event:Connect(function(player)
		if player == self.player then
			self:OnProfileLoaded()
		end
	end)
	self:AddConnection(connection)

	-- Listen for claim requests from client
	local claimConnection = RemoteService:Connect(RemoteDefinitions.Events.CLAIM_PLAYTIME_REWARD, function(player, data)
		if player == self.player then
			self:HandleClaimRequest(data)
		end
	end)
	self:AddConnection(claimConnection)

	print("[PlaytimeComponent] Initialized for", self.player.Name)
end

-- Called when profile is loaded
function PlaytimeComponent:OnProfileLoaded()
	local profile = self:GetProfile()
	if not profile then
		warn("[PlaytimeComponent] Profile not available")
		return
	end

	-- Ensure playtime data exists (for existing players without this field)
	if not profile.playtime then
		profile.playtime = {
			totalSeconds = 0,
			claimedRewards = {},
		}
	end

	-- Initialize lastNotifiedTiers with already-available tiers
	-- so we don't spam notifications for rewards they already earned
	for tier = 1, TOTAL_REWARDS do
		if profile.playtime.totalSeconds >= REWARDS[tier].time then
			self.lastNotifiedTiers[tier] = true
		end
	end

	-- Send initial state to client
	self:SendInitialState()

	-- Send initial daily stats to client (for leaderboard signposts)
	-- Check daily reset first to ensure stats are current
	local LeaderboardManager = require(game:GetService("ServerScriptService").Systems.LeaderboardManager)
	LeaderboardManager.CheckDailyReset(profile)

	RemoteService:FireClient(self.player, RemoteDefinitions.Events.DAILY_STATS_INIT, {
		dataCollectedToday = profile.stats and profile.stats.dataCollectedToday or 0,
		playtimeToday = profile.stats and profile.stats.playtimeToday or 0,
		serverTime = workspace:GetServerTimeNow(),
	})

	-- Start tracking playtime
	self:StartPlaytimeTracking()
end

-- Send initial playtime state to client
function PlaytimeComponent:SendInitialState()
	local profile = self:GetProfile()
	if not profile then return end

	local allClaimed = #profile.playtime.claimedRewards >= TOTAL_REWARDS

	RemoteService:FireClient(self.player, RemoteDefinitions.Events.PLAYTIME_INIT, {
		totalSeconds = profile.playtime.totalSeconds,
		claimedRewards = profile.playtime.claimedRewards,
		allClaimed = allClaimed,
	})

	print("[PlaytimeComponent] Sent initial state to", self.player.Name, "- totalSeconds:", profile.playtime.totalSeconds)
end

-- Start the playtime tracking loop
function PlaytimeComponent:StartPlaytimeTracking()
	if self.trackingActive then return end
	self.trackingActive = true

	task.spawn(function()
		while self.trackingActive and self:IsPlayerValid() do
			task.wait(1)

			if not self.trackingActive then break end

			local profile = self:GetProfile()
			if not profile or not profile.playtime then continue end

			-- Increment playtime
			-- Increment playtime
			profile.playtime.totalSeconds = profile.playtime.totalSeconds + 1

			-- Track daily playtime for leaderboards
			if profile.stats then
				profile.stats.playtimeToday = (profile.stats.playtimeToday or 0) + 1
			end

			-- Check for newly available rewards
			local newlyAvailable = self:CheckForNewRewards(profile)

			-- If new rewards became available, notify client
			if #newlyAvailable > 0 then
				RemoteService:FireClient(self.player, RemoteDefinitions.Events.PLAYTIME_UPDATE, {
					totalSeconds = profile.playtime.totalSeconds,
					newlyAvailableTiers = newlyAvailable,
				})
				print("[PlaytimeComponent] New rewards available for", self.player.Name, "- tiers:", table.concat(newlyAvailable, ", "))
			end
		end

		print("[PlaytimeComponent] Tracking stopped for", self.player.Name)
	end)

	print("[PlaytimeComponent] Started tracking for", self.player.Name)
end

-- Check for rewards that just became available
function PlaytimeComponent:CheckForNewRewards(profile)
	local newlyAvailable = {}

	for tier = 1, TOTAL_REWARDS do
		local rewardData = REWARDS[tier]
		local alreadyClaimed = table.find(profile.playtime.claimedRewards, tier) ~= nil
		local alreadyNotified = self.lastNotifiedTiers[tier]
		local timeReached = profile.playtime.totalSeconds >= rewardData.time

		if timeReached and not alreadyClaimed and not alreadyNotified then
			table.insert(newlyAvailable, tier)
			self.lastNotifiedTiers[tier] = true
		end
	end

	return newlyAvailable
end

-- Get all tiers that are available but not yet claimed
function PlaytimeComponent:GetAvailableTiers()
	local profile = self:GetProfile()
	if not profile or not profile.playtime then return {} end

	local available = {}

	for tier = 1, TOTAL_REWARDS do
		local rewardData = REWARDS[tier]
		local alreadyClaimed = table.find(profile.playtime.claimedRewards, tier) ~= nil
		local timeReached = profile.playtime.totalSeconds >= rewardData.time

		if timeReached and not alreadyClaimed then
			table.insert(available, tier)
		end
	end

	return available
end

-- Handle claim request from client
function PlaytimeComponent:HandleClaimRequest(data)
	if not data or not data.tier then
		warn("[PlaytimeComponent] Invalid claim request from", self.player.Name)
		return
	end

	local tier = data.tier
	local success, errorMsg = self:ClaimReward(tier)

	if not success then
		warn("[PlaytimeComponent] Claim failed for", self.player.Name, "- tier:", tier, "- reason:", errorMsg)
	end
end

-- Claim a specific reward tier
function PlaytimeComponent:ClaimReward(tier)
	local profile = self:GetProfile()
	if not profile or not profile.playtime then
		return false, "Profile not available"
	end

	-- Validate tier exists
	if tier < 1 or tier > TOTAL_REWARDS then
		return false, "Invalid tier"
	end

	local rewardData = REWARDS[tier]

	-- Validate time requirement met
	if profile.playtime.totalSeconds < rewardData.time then
		return false, "Time requirement not met"
	end

	-- Validate not already claimed
	if table.find(profile.playtime.claimedRewards, tier) then
		return false, "Already claimed"
	end

	-- Grant the reward
	local grantSuccess = self:GrantReward(rewardData)
	if not grantSuccess then
		return false, "Failed to grant reward"
	end

	-- Mark as claimed
	table.insert(profile.playtime.claimedRewards, tier)

	-- Check if all rewards are now claimed
	local allClaimed = #profile.playtime.claimedRewards >= TOTAL_REWARDS

	-- Notify client
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.PLAYTIME_REWARD_CLAIMED, {
		tier = tier,
		rewardData = {
			type = rewardData.type,
			name = rewardData.name,
			amount = rewardData.amount,
			itemId = rewardData.itemId,
		},
		allClaimed = allClaimed,
	})

	print("[PlaytimeComponent] Reward claimed by", self.player.Name, "- tier:", tier, "- reward:", rewardData.name)

	return true
end

-- Grant a reward to the player
function PlaytimeComponent:GrantReward(rewardData)
	local profile = self:GetProfile()
	if not profile then return false end

	if rewardData.type == "money" then
		-- Grant money
		profile.money = (profile.money or 0) + rewardData.amount

		-- Notify client of money update
		RemoteService:FireClient(self.player, RemoteDefinitions.Events.MONEY_UPDATE, profile.money)

		print("[PlaytimeComponent] Granted", rewardData.amount, "money to", self.player.Name)
		return true

	elseif rewardData.type == "bot" or rewardData.type == "cube" then
		-- Grant bot or cube via InventoryComponent
		local inventoryComponent = self.playerServer:GetComponent("Inventory")
		if not inventoryComponent then
			warn("[PlaytimeComponent] InventoryComponent not found")
			return false
		end

		local itemType = rewardData.type == "bot" and "bot" or "cube"
		local tool = inventoryComponent:AddItemWithTool(itemType, rewardData.itemId)

		if tool then
			print("[PlaytimeComponent] Granted", rewardData.itemId, "to", self.player.Name)
			return true
		else
			warn("[PlaytimeComponent] Failed to grant item:", rewardData.itemId)
			return false
		end
	end

	warn("[PlaytimeComponent] Unknown reward type:", rewardData.type)
	return false
end

-- Cleanup
function PlaytimeComponent:Cleanup()
	self.trackingActive = false
	self.lastNotifiedTiers = {}
	BaseComponent.Cleanup(self)
end

return PlaytimeComponent
