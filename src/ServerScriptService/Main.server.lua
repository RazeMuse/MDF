-- ServerScriptService/Main.lua
-- Server entry point - initializes all systems

local ServerScriptService = game:GetService("ServerScriptService")

-- Initialize player system (handles PlayerAdded/Removing)
require(ServerScriptService.Systems.PlayerServerManager)

-- Initialize purchase system (Robux products & gamepasses)
require(ServerScriptService.Systems.PurchaseManager)

-- Initialize signpost display system
require(ServerScriptService.Systems.SignpostManager)

-- Initialize like system
require(ServerScriptService.Systems.LikeManager)

-- Initialize admin commands
require(ServerScriptService.Systems.AdminCommands)

-- Initialize shop system
require(ServerScriptService.Systems.ShopManager)

-- Initialize raid system
require(ServerScriptService.Systems.RaidManager)

-- Initialize leaderboard system (OrderedDataStore writes for leaderboards)
require(ServerScriptService.Systems.LeaderboardManager)

-- Initialize group reward system
require(ServerScriptService.Systems.GroupRewardManager)

-- Initialize invite friends system
local InviteFriendsManager = require(ServerScriptService.Systems.InviteFriendsManager)
InviteFriendsManager.Initialize()

print("[Main] Server initialized")
