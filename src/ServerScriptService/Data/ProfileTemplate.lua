-- ServerScriptService/Data/ProfileTemplate.lua
-- Template for player profile data structure
-- This is the SINGLE SOURCE OF TRUTH for player data schema
--
-- To add new data fields:
-- 1. Add them here with default values
-- 2. Existing players automatically get new fields on next login (deep merge)

local ProfileTemplate = {
	-- === CORE DATA ===
	money = 500,
	displayName = "",
	receivedLikes = 0,
	likedBases = {},  -- { [targetUserId] = true, ... }
	groupRewardClaimed = false,  -- One-time group reward claim
	hasSeenFavouritePrompt = false,  -- One-time favourite game prompt
	invitedFriends = {},  -- Array of UserIds (numbers) who joined via this player's invite

	-- === GAME DATA (expand as needed) ===
	inventory = {
		bots = {},   -- Array of {itemId = "bot1", uuid = "abc-123"}
		cubes = {},  -- Array of {itemId = "cube1", uuid = "xyz-789"}
	},

	placedItems = {
		bots = {},   -- Array of {itemId, uuid, position = {x, y, z}, rotation = 0}
		cubes = {},  -- Array of {itemId, uuid, position = {x, y, z}, rotation = 0, currentStorage = 0}
	},

	settings = {
		musicEnabled = true,
		sfxEnabled = true,
	},

	-- === TUTORIAL ===
	tutorialCompleted = false,

	-- === PLAYTIME REWARDS ===
	playtime = {
		totalSeconds = 0,      -- Cumulative playtime (persisted)
		claimedRewards = {},   -- Array of claimed tier numbers: {1, 2, 3, ...}
	},

	-- === LEADERBOARD STATS ===
	stats = {
		-- All-time stats
		totalDataCollected = 0,
		totalDataStolen = 0,
		totalRobuxSpent = 0,

		-- Daily stats (reset at midnight UTC)
		dataCollectedToday = 0,
		playtimeToday = 0,
		lastDailyReset = "",       -- Date string "YYYY-MM-DD"

		-- GamePass tracking (prevents double-counting)
		countedGamePasses = {},    -- { [gamePassId] = true }
	},

	-- === SYSTEM DATA ===
	timestamps = {
		firstJoined = 0,
		lastSave = 0,
		playTime = 0,
	},

	dataVersion = 1,
}

return ProfileTemplate
