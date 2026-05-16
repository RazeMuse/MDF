-- ReplicatedStorage/Shared/Constants.lua
-- Game configuration constants

local Constants = {}

-- === GAMEPASSES ===
Constants.Gamepasses = {
	AUTOCOLLECT = {
		id = 1693133734,
		name = "Auto-Collect",
		interval = 5, -- seconds between autocollect
	},
}

-- === PLAYTIME REWARDS ===
Constants.PlaytimeRewards = {
	{time = 15,   type = "money", amount = 500,    name = "500 Data"},
	{time = 30,   type = "money", amount = 1000,   name = "1,000 Data"},
	{time = 60,   type = "bot",   itemId = "Retro", name = "Retro Bot"},
	{time = 120,  type = "cube",  itemId = "ByteCube", name = "ByteCube"},
	{time = 180,  type = "money", amount = 5000,   name = "5,000 Data"},
	{time = 300,  type = "money", amount = 10000,  name = "10,000 Data"},
	{time = 600,  type = "bot",   itemId = "Chip",  name = "Chip Bot"},
	{time = 1200, type = "cube",  itemId = "CacheCube", name = "CacheCube"},
	{time = 1800, type = "money", amount = 50000,  name = "50,000 Data"},
	{time = 2700, type = "bot",   itemId = "Clicker", name = "Clicker Bot"},
	{time = 3600, type = "bot",   itemId = "Sprout", name = "Sprout Bot"},
}

return Constants