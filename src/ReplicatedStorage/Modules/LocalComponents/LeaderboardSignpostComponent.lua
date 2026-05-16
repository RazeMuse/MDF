-- ReplicatedStorage/Modules/LocalComponents/LeaderboardSignpostComponent.lua
-- Updates the daily leaderboard signposts with the local player's stats
-- Data signpost: updates on server sync (after collection events)
-- Playtime signpost: client-side calculation from last sync (no server traffic)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local MoneyFormatter = require(ReplicatedStorage.Shared.MoneyFormatter)

local LeaderboardSignpostComponent = {}
LeaderboardSignpostComponent.__index = LeaderboardSignpostComponent

function LeaderboardSignpostComponent.new(playerClient)
	local self = setmetatable({}, LeaderboardSignpostComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- Cached signpost label references
	self.dataAmountLabel = nil
	self.playAmountLabel = nil

	-- Playtime tracking for client-side calculation
	self.playtimeAtSync = 0
	self.syncTime = 0
	self.trackingActive = false

	self:Initialize()
	return self
end

function LeaderboardSignpostComponent:Initialize()
	-- Cache signpost label references
	self:CacheSignpostLabels()

	-- Listen for daily stats sync from server
	self:ConnectRemote(RemoteDefinitions.Events.DAILY_STATS_INIT, function(stats)
		self:OnDailyStatsReceived(stats)
	end)
end

function LeaderboardSignpostComponent:CacheSignpostLabels()
	local leaderboards = Workspace:FindFirstChild("Leaderboards")
	if not leaderboards then
		warn("[LeaderboardSignpostComponent] Leaderboards folder not found in Workspace")
		return
	end

	-- Data signpost: Leaderboards > DataSignpost > Head > SurfaceGui > MainFrame > Frame > DataAmount
	local dataSignpost = leaderboards:FindFirstChild("DataSignpost")
	if dataSignpost then
		local head = dataSignpost:FindFirstChild("Head")
		if head then
			local gui = head:FindFirstChild("SurfaceGui")
			if gui then
				local mainFrame = gui:FindFirstChild("MainFrame")
				if mainFrame then
					local frame = mainFrame:FindFirstChild("Frame")
					if frame then
						self.dataAmountLabel = frame:FindFirstChild("DataAmount")
					end
				end
			end
		end
	end

	-- Playtime signpost: Leaderboards > PlaytimeSignpost > Head > SurfaceGui > MainFrame > Frame > PlayAmount
	local playtimeSignpost = leaderboards:FindFirstChild("PlaytimeSignpost")
	if playtimeSignpost then
		local head = playtimeSignpost:FindFirstChild("Head")
		if head then
			local gui = head:FindFirstChild("SurfaceGui")
			if gui then
				local mainFrame = gui:FindFirstChild("MainFrame")
				if mainFrame then
					local frame = mainFrame:FindFirstChild("Frame")
					if frame then
						self.playAmountLabel = frame:FindFirstChild("PlayAmount")
					end
				end
			end
		end
	end

	if not self.dataAmountLabel then
		warn("[LeaderboardSignpostComponent] DataAmount label not found")
	end
	if not self.playAmountLabel then
		warn("[LeaderboardSignpostComponent] PlayAmount label not found")
	end
end

function LeaderboardSignpostComponent:OnDailyStatsReceived(stats)
	if not stats then return end

	-- Update data collected display
	if self.dataAmountLabel then
		self.dataAmountLabel.Text = MoneyFormatter.FormatNoPrefix(stats.dataCollectedToday or 0)
	end

	-- Store playtime sync point for client-side calculation
	self.playtimeAtSync = stats.playtimeToday or 0
	self.syncTime = stats.serverTime or workspace:GetServerTimeNow()

	-- Update playtime display immediately
	self:UpdatePlaytimeDisplay()

	-- Start playtime tracking loop if not already running
	if not self.trackingActive then
		self:StartPlaytimeTracking()
	end
end

function LeaderboardSignpostComponent:UpdatePlaytimeDisplay()
	if not self.playAmountLabel then return end

	-- Calculate current playtime based on elapsed time since last sync
	local elapsed = workspace:GetServerTimeNow() - self.syncTime
	local currentPlaytime = self.playtimeAtSync + elapsed
	local minutes = math.floor(currentPlaytime / 60)
	self.playAmountLabel.Text = string.format("%dm", minutes)
end

function LeaderboardSignpostComponent:StartPlaytimeTracking()
	self.trackingActive = true

	task.spawn(function()
		while self.trackingActive do
			task.wait(1)
			if not self.trackingActive then break end
			self:UpdatePlaytimeDisplay()
		end
	end)
end

function LeaderboardSignpostComponent:ConnectRemote(eventName, handler)
	local connection = RemoteService:Connect(eventName, handler)
	if connection then
		table.insert(self.connections, connection)
	end
end

function LeaderboardSignpostComponent:Cleanup()
	self.trackingActive = false

	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}
end

return LeaderboardSignpostComponent
