-- ReplicatedStorage/Shared/RemoteDefinitions.lua
-- Registry of all RemoteEvent and RemoteFunction names
-- This is the SINGLE SOURCE OF TRUTH for client-server communication

local RemoteDefinitions = {}

RemoteDefinitions.Events = {
	-- === CORE EVENTS ===
	SYNC_INITIAL_DATA = "SyncInitialData",        -- Server -> Client: Send starting data (also signals profile ready)
	REQUEST_INITIAL_DATA = "RequestInitialData",  -- Client -> Server: Request initial sync
	
	-- === GAME EVENTS ===
	MONEY_UPDATE = "MoneyUpdate",           -- Server -> Client: Money changed
	
	-- === SHOP EVENTS ===
	PURCHASE_ITEM = "PurchaseItem",         -- Client -> Server: Request purchase (money)
	PURCHASE_ROBUX = "PurchaseRobux",       -- Client -> Server: Request Robux purchase prompt
	PURCHASE_RESULT = "PurchaseResult",     -- Server -> Client: Purchase outcome
	STOCK_UPDATE = "StockUpdate",           -- Server -> All Clients: Stock changed (for restocking later)
	
	-- === PLACEMENT EVENTS ===
	PLACE_ITEM = "PlaceItem",               -- Client -> Server: Request placement
	PLACE_ITEM_RESULT = "PlaceItemResult",  -- Server -> Client: Placement outcome
	
	-- === DATA FARM EVENTS ===
	CUBE_DATA_UPDATE = "CubeDataUpdate",      -- Server -> Client: cube storage changed
	CUBE_COLLECTED = "CubeCollected",         -- Server -> Client: collection feedback
	OFFLINE_PROGRESS = "OfflineProgress",     -- Server -> Client: show offline earnings popup
	
	-- === RAID/STEAL EVENTS ===
	STEAL_START = "StealStart",                       -- Client -> Server: request sap connection
	STEAL_STOP = "StealStop",                         -- Client -> Server: end sap connection
	STEAL_UPDATE = "StealUpdate",                     -- Server -> Client: sap progress (amount stolen)
	STEAL_CONNECTION_MADE = "StealConnectionMade",    -- Server -> Client: beam established
	STEAL_CONNECTION_BROKEN = "StealConnectionBroken", -- Server -> Client: connection ended
	RAID_ALERT = "RaidAlert",
	
	-- === TUTORIAL EVENTS ===
	TUTORIAL_INIT = "TutorialInit",               -- Server -> Client: Start tutorial (step number or nil to skip)
	TUTORIAL_COMPLETE = "TutorialComplete",       -- Client -> Server: Mark tutorial as completed
	
	-- === INVENTORY EVENTS ===
	ITEMS_RETURNED = "ItemsReturned",             -- Server -> Client: Items returned to inventory (base changed)
	
	-- === GROUP REWARD EVENTS ===
	CLAIM_GROUP_REWARD = "ClaimGroupReward",      -- Client -> Server: Request group reward claim
	GROUP_REWARD_RESULT = "GroupRewardResult",    -- Server -> Client: Claim result (success/failure)
	
	-- === PROMPT EVENTS ===
	MARK_FAVOURITE_PROMPT_SEEN = "MarkFavouritePromptSeen",  -- Client -> Server: Mark favourite prompt as shown
	
	-- === INVITE FRIENDS EVENTS ===
	FRIENDS_BONUS_UPDATE = "FriendsBonusUpdate",  -- Server -> Client: Bonus changed (new friend joined)
	
	-- === AUTOCOLLECT EVENTS ===
	AUTOCOLLECT_STATUS = "AutocollectStatus",     -- Server -> Client: Autocollect ownership status
	
	-- === PLAYTIME REWARDS EVENTS ===
	PLAYTIME_INIT = "PlaytimeInit",                     -- Server -> Client: {totalSeconds, claimedRewards, allClaimed}
	PLAYTIME_UPDATE = "PlaytimeUpdate",                 -- Server -> Client: {totalSeconds, newlyAvailableTiers}
	PLAYTIME_REWARD_CLAIMED = "PlaytimeRewardClaimed",  -- Server -> Client: {tier, rewardData, allClaimed}
	CLAIM_PLAYTIME_REWARD = "ClaimPlaytimeReward",      -- Client -> Server: {tier}
	
	-- === LEADERBOARD EVENTS ===
	DAILY_STATS_INIT = "DailyStatsInit",          -- Server -> Client: {dataCollectedToday, playtimeToday, serverTime}
}

RemoteDefinitions.Functions = {
	-- Remote functions for request/response patterns
}

-- Make the table read-only
return setmetatable({}, {
	__index = RemoteDefinitions,
	__newindex = function()
		error("RemoteDefinitions is read-only")
	end,
	__metatable = "Protected"
})
