-- ServerScriptService/Systems/LeaderboardManager.lua
-- Pushes player stats to OrderedDataStores for leaderboards
-- Singleton pattern - auto-initializes when required

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local LeaderboardManager = {}

-- Track initialization
local initialized = false

-- === CONFIGURATION ===
local MAX_PLAYERS = 8
local DATA_COLLECTED_INTERVAL = 60   -- 1 minute
local PLAYTIME_INTERVAL = 120        -- 2 minutes
local WRITES_PER_SECOND = 2          -- Conservative limit (120/min, well under budget)

-- === DATASTORE REFERENCES (cached) ===
local datastores = {
	allTimeDataCollected = DataStoreService:GetOrderedDataStore("AllTimeDataCollected"),
	allTimeRobuxSpent = DataStoreService:GetOrderedDataStore("AllTimeRobuxSpent"),
	allTimePlaytime = DataStoreService:GetOrderedDataStore("AllTimePlaytime"),
	allTimeDataStolen = DataStoreService:GetOrderedDataStore("AllTimeDataStolen"),
}

-- === STATE ===
local writeQueue = {}                    -- Queue of pending writes
local lastWrittenValues = {}             -- [UserId] = { dataCollected = X, ... }
local playerIndices = {}                 -- [UserId] = index (1-8) for staggering
local nextPlayerIndex = 1

-- Daily datastore cache (refreshes when date changes)
local dailyDatastoreCache = {
	dateStr = "",
	dailyData = nil,
	dailyPlaytime = nil,
}

-- === HELPER FUNCTIONS ===

-- Get player's profile from PlayerServer
local function getPlayerProfile(player)
	local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	local playerServer = PlayerServerManager.GetPlayerServer(player)
	
	if not playerServer then
		return nil
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent then
		return nil
	end
	
	return profileComponent:GetProfileDataRef()
end

-- Get current UTC date string
local function getUTCDateString()
	return os.date("!%Y-%m-%d")
end

-- Get or create daily datastore (with date change detection)
local function getDailyDatastore(prefix)
	local dateStr = getUTCDateString()
	
	-- Refresh cache if date changed
	if dateStr ~= dailyDatastoreCache.dateStr then
		dailyDatastoreCache.dateStr = dateStr
		dailyDatastoreCache.dailyData = DataStoreService:GetOrderedDataStore("DailyData_" .. dateStr)
		dailyDatastoreCache.dailyPlaytime = DataStoreService:GetOrderedDataStore("DailyPlaytime_" .. dateStr)
		
		-- Clear last written values for daily stats (new day = new datastore)
		for userId, values in pairs(lastWrittenValues) do
			values.dataCollectedToday = nil
			values.playtimeToday = nil
		end
		
		print("[LeaderboardManager] Date changed to", dateStr, "- refreshed daily datastores")
	end
	
	if prefix == "DailyData_" then
		return dailyDatastoreCache.dailyData
	else
		return dailyDatastoreCache.dailyPlaytime
	end
end

-- === DAILY RESET ===

-- Check and perform daily reset for a player's stats
function LeaderboardManager.CheckDailyReset(profile)
	if not profile or not profile.stats then return false end
	
	local today = getUTCDateString()
	
	if profile.stats.lastDailyReset ~= today then
		profile.stats.dataCollectedToday = 0
		profile.stats.playtimeToday = 0
		profile.stats.lastDailyReset = today
		print("[LeaderboardManager] Daily reset performed for player")
		return true
	end
	return false
end

-- === WRITE QUEUE SYSTEM ===

-- Process write queue at controlled rate
local function processWriteQueue()
	while true do
		if #writeQueue > 0 then
			local job = table.remove(writeQueue, 1)
			local success, err = pcall(function()
				job.datastore:SetAsync(job.key, job.value)
			end)
			
			if success then
				if job.onSuccess then
					job.onSuccess()
				end
			else
				warn("[LeaderboardManager] Write failed:", job.key, "-", err)
			end
		end
		task.wait(1 / WRITES_PER_SECOND)
	end
end

-- Queue a write (with change detection)
local function queueWrite(userId, statName, datastore, key, newValue)
	local lastValues = lastWrittenValues[userId]
	if not lastValues then
		lastValues = {}
		lastWrittenValues[userId] = lastValues
	end
	
	-- Skip if value hasn't changed
	if lastValues[statName] == newValue then
		return
	end
	
	table.insert(writeQueue, {
		datastore = datastore,
		key = key,
		value = newValue,
		onSuccess = function()
			lastValues[statName] = newValue
		end
	})
end

-- Force write immediately (bypasses queue, used for critical writes on leave)
local function forceWrite(datastore, key, value)
	local success, err = pcall(function()
		datastore:SetAsync(key, value)
	end)
	
	if not success then
		warn("[LeaderboardManager] Force write failed:", key, "-", err)
	end
end

-- === STAT UPDATE FUNCTIONS ===

-- Update data collected stats (called every 1 minute, staggered)
local function updateDataCollected(player, profile)
	if not profile or not profile.stats then return end
	
	local userId = player.UserId
	local statKey = tostring(userId)
	
	-- All-time data collected
	queueWrite(userId, "dataCollected", datastores.allTimeDataCollected,
		"DataCollected_" .. statKey, profile.stats.totalDataCollected or 0)
	
	-- Daily data collected
	local dailyDataStore = getDailyDatastore("DailyData_")
	queueWrite(userId, "dataCollectedToday", dailyDataStore,
		"DailyData_" .. statKey, profile.stats.dataCollectedToday or 0)
end

-- Update playtime stats (called every 2 minutes, staggered)
local function updatePlaytime(player, profile)
	if not profile then return end
	
	local userId = player.UserId
	local statKey = tostring(userId)
	
	-- All-time playtime (from playtime.totalSeconds)
	local totalPlaytime = profile.playtime and profile.playtime.totalSeconds or 0
	queueWrite(userId, "playtime", datastores.allTimePlaytime,
		"Playtime_" .. statKey, totalPlaytime)
	
	-- Daily playtime (from stats.playtimeToday)
	local dailyPlaytime = profile.stats and profile.stats.playtimeToday or 0
	local dailyPlaytimeStore = getDailyDatastore("DailyPlaytime_")
	queueWrite(userId, "playtimeToday", dailyPlaytimeStore,
		"DailyPlaytime_" .. statKey, dailyPlaytime)
end

-- Event-driven: Update data stolen (called from RaidManager)
function LeaderboardManager.OnDataStolen(player, profile)
	if not profile or not profile.stats then return end
	
	local userId = player.UserId
	local statKey = tostring(userId)
	
	queueWrite(userId, "dataStolen", datastores.allTimeDataStolen,
		"DataStolen_" .. statKey, profile.stats.totalDataStolen or 0)
end

-- Event-driven: Update robux spent (called from PurchaseManager)
function LeaderboardManager.OnRobuxSpent(player, profile)
	if not profile or not profile.stats then return end
	
	local userId = player.UserId
	local statKey = tostring(userId)
	
	queueWrite(userId, "robuxSpent", datastores.allTimeRobuxSpent,
		"RobuxSpent_" .. statKey, profile.stats.totalRobuxSpent or 0)
end

-- === PLAYER LIFECYCLE ===

-- Called when player joins
local function onPlayerAdded(player)
	playerIndices[player.UserId] = nextPlayerIndex
	nextPlayerIndex = (nextPlayerIndex % MAX_PLAYERS) + 1
end

-- Called when player leaves - flush all stats immediately
local function onPlayerRemoving(player)
	local profile = getPlayerProfile(player)
	if not profile then return end
	
	local userId = player.UserId
	local statKey = tostring(userId)
	
	print("[LeaderboardManager] Flushing stats for", player.Name)
	
	-- Force write all stats immediately (player is leaving)
	if profile.stats then
		forceWrite(datastores.allTimeDataCollected, "DataCollected_" .. statKey, profile.stats.totalDataCollected or 0)
		forceWrite(datastores.allTimeDataStolen, "DataStolen_" .. statKey, profile.stats.totalDataStolen or 0)
		forceWrite(datastores.allTimeRobuxSpent, "RobuxSpent_" .. statKey, profile.stats.totalRobuxSpent or 0)
		
		-- Daily stats
		local dailyDataStore = getDailyDatastore("DailyData_")
		local dailyPlaytimeStore = getDailyDatastore("DailyPlaytime_")
		forceWrite(dailyDataStore, "DailyData_" .. statKey, profile.stats.dataCollectedToday or 0)
		forceWrite(dailyPlaytimeStore, "DailyPlaytime_" .. statKey, profile.stats.playtimeToday or 0)
	end
	
	-- All-time playtime
	if profile.playtime then
		forceWrite(datastores.allTimePlaytime, "Playtime_" .. statKey, profile.playtime.totalSeconds or 0)
	end
	
	-- Cleanup
	lastWrittenValues[userId] = nil
	playerIndices[userId] = nil
end

-- === STAGGERED UPDATE LOOPS ===

-- Data collected loop (1 minute interval, staggered across players)
local function startDataCollectedLoop()
	local staggerOffset = DATA_COLLECTED_INTERVAL / MAX_PLAYERS  -- 7.5 sec per player
	
	task.spawn(function()
		while true do
			for _, player in ipairs(Players:GetPlayers()) do
				local profile = getPlayerProfile(player)
				if profile then
					LeaderboardManager.CheckDailyReset(profile)
					updateDataCollected(player, profile)
				end
				task.wait(staggerOffset)  -- Stagger between players
			end
			-- If fewer than MAX_PLAYERS, wait remaining time
			local playerCount = #Players:GetPlayers()
			if playerCount < MAX_PLAYERS then
				task.wait(staggerOffset * (MAX_PLAYERS - playerCount))
			end
		end
	end)
end

-- Playtime loop (2 minute interval, staggered across players)
local function startPlaytimeLoop()
	local staggerOffset = PLAYTIME_INTERVAL / MAX_PLAYERS  -- 15 sec per player
	
	task.spawn(function()
		while true do
			for _, player in ipairs(Players:GetPlayers()) do
				local profile = getPlayerProfile(player)
				if profile then
					updatePlaytime(player, profile)
				end
				task.wait(staggerOffset)
			end
			local playerCount = #Players:GetPlayers()
			if playerCount < MAX_PLAYERS then
				task.wait(staggerOffset * (MAX_PLAYERS - playerCount))
			end
		end
	end)
end

-- === PUBLIC API ===

-- Get write queue length (for debugging)
function LeaderboardManager.GetQueueLength()
	return #writeQueue
end

-- Manually trigger a flush for a player (for testing)
function LeaderboardManager.FlushPlayer(player)
	onPlayerRemoving(player)
end

-- === INITIALIZATION ===

function LeaderboardManager.Initialize()
	if initialized then
		warn("[LeaderboardManager] Already initialized!")
		return
	end
	
	-- Connect player events
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	
	-- Assign indices to existing players (in case of late initialization)
	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
	
	-- Start write queue processor
	task.spawn(processWriteQueue)
	
	-- Start staggered update loops
	startDataCollectedLoop()
	startPlaytimeLoop()
	
	initialized = true
	print("[LeaderboardManager] Initialized - write queue active, update loops started")
end

-- Auto-initialize when required
LeaderboardManager.Initialize()

return LeaderboardManager
