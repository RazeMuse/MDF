--[[
  Leaderboard Settings Configuration
  Configure each leaderboard type here
]]

local MoneyFormatter = require(game.ReplicatedStorage.Shared.MoneyFormatter)

local Settings = {}

-- Available leaderboard types
Settings.BOARD_TYPES = {
	-- === ALL-TIME LEADERBOARDS ===
	
	DATA_COLLECTED = {
		DATA_STORE = "AllTimeDataCollected",
		STAT_PREFIX = "DataCollected_",
		BOARD_TITLE = "TOP DATA FARMERS",
		FORMAT_VALUE = function(value)
			return MoneyFormatter.FormatNoPrefix(value)
		end
	},

	ROBUX_SPENT = {
		DATA_STORE = "AllTimeRobuxSpent",
		STAT_PREFIX = "RobuxSpent_",
		BOARD_TITLE = "TOP SUPPORTERS",
		FORMAT_VALUE = function(value)
			return MoneyFormatter.FormatNoPrefix(value)
		end
	},

	PLAYTIME = {
		DATA_STORE = "AllTimePlaytime",
		STAT_PREFIX = "Playtime_",
		BOARD_TITLE = "MOST DEDICATED",
		FORMAT_VALUE = function(value)
			-- Convert seconds to hours with 1 decimal
			local hours = value / 3600
			return string.format("%.1fh", hours)
		end
	},

	DATA_STOLEN = {
		DATA_STORE = "AllTimeDataStolen",
		STAT_PREFIX = "DataStolen_",
		BOARD_TITLE = "TOP RAIDERS",
		FORMAT_VALUE = function(value)
			return MoneyFormatter.FormatNoPrefix(value)
		end
	},

	-- === DAILY LEADERBOARDS ===
	
	DAILY_DATA_COLLECTED = {
		DATA_STORE_PREFIX = "DailyData_",  -- Will append date
		STAT_PREFIX = "DailyData_",
		BOARD_TITLE = "TODAY'S TOP FARMERS",
		IS_DAILY = true,
		FORMAT_VALUE = function(value)
			return MoneyFormatter.FormatNoPrefix(value)
		end
	},

	DAILY_PLAYTIME = {
		DATA_STORE_PREFIX = "DailyPlaytime_",  -- Will append date
		STAT_PREFIX = "DailyPlaytime_",
		BOARD_TITLE = "TODAY'S MOST ACTIVE",
		IS_DAILY = true,
		FORMAT_VALUE = function(value)
			-- Convert seconds to minutes
			local minutes = math.floor(value / 60)
			return string.format("%dm", minutes)
		end
	},
}

-- Update interval in minutes
Settings.LEADERBOARD_UPDATE = 5

-- Debug mode
Settings.DO_DEBUG = false

return Settings
