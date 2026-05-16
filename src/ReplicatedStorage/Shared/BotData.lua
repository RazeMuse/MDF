-- ReplicatedStorage/Shared/BotData.lua
-- Single source of truth for all bot data (display and game logic)

local BotData = {}

-- Bot definitions ordered by progression
BotData.Bots = {
	-- Standard Bots (1-9)
	{
		id = "Pixel",
		displayName = "Pixel",
		order = 1,
		collectRate = 1,
		price = 100,
		scale = 0.05,
		devProductId = 3520544622,
		imageId = "rbxassetid://126073948485915", -- Placeholder
	},
	{
		id = "Beacon",
		displayName = "Beacon",
		order = 2,
		collectRate = 3,
		price = 250,
		scale = 0.05,
		devProductId = 3520544855,
		imageId = "rbxassetid://75333638088493", -- Placeholder
	},
	{
		id = "Buzzbyte",
		displayName = "Buzzbyte",
		order = 3,
		collectRate = 5,
		price = 500,
		scale = 0.06,
		devProductId = 3520545151,
		imageId = "rbxassetid://94099859365350", -- Placeholder
	},
	{
		id = "Retro",
		displayName = "Retro",
		order = 4,
		collectRate = 10,
		price = 1000,
		scale = 0.06,
		devProductId = 3520545460,
		imageId = "rbxassetid://97739032598051", -- Placeholder
	},
	{
		id = "Chip",
		displayName = "Chip",
		order = 5,
		collectRate = 25,
		price = 25000,
		scale = 0.07,
		devProductId = 3520545629,
		imageId = "rbxassetid://91696631267311", -- Placeholder
	},
	{
		id = "Clicker",
		displayName = "Clicker",
		order = 6,
		collectRate = 100,
		price = 100000,
		scale = 0.07,
		devProductId = 3520545854,
		imageId = "rbxassetid://108348248402849", -- Placeholder
	},
	{
		id = "Sprout",
		displayName = "Sprout",
		order = 7,
		collectRate = 250,
		price = 250000,
		scale = 0.08,
		devProductId = 3520546361,
		imageId = "rbxassetid://121174454725957", -- Placeholder
	},
	{
		id = "Bloom",
		displayName = "Bloom",
		order = 8,
		collectRate = 500,
		price = 1000000,
		scale = 0.08,
		devProductId = 3520546529,
		imageId = "rbxassetid://138007099322027", -- Placeholder
	},
	{
		id = "Hopper",
		displayName = "Hopper",
		order = 9,
		collectRate = 1000,
		price = 2500000,
		scale = 0.09,
		devProductId = 3520546864,
		imageId = "rbxassetid://138501674356831", -- Placeholder
	},
	-- Special Bots (10-18)
	{
		id = "Glitch",
		displayName = "Glitch",
		order = 10,
		collectRate = 2500,
		price = 10000000,
		scale = 0.09,
		devProductId = 3520547030,
		imageId = "rbxassetid://72039665952677", -- Placeholder
	},
	{
		id = "Arcade",
		displayName = "Arcade",
		order = 11,
		collectRate = 5000,
		price = 25000000,
		scale = 0.1,
		devProductId = 3520547412,
		imageId = "rbxassetid://77877305966604", -- Placeholder
	},
	{
		id = "Pulse",
		displayName = "Pulse",
		order = 12,
		collectRate = 10000,
		price = 100000000,
		scale = 0.1,
		devProductId = 3520547635,
		imageId = "rbxassetid://108259355052755", -- Placeholder
	},
	{
		id = "Firewall",
		displayName = "Firewall",
		order = 13,
		collectRate = 25000,
		price = 1000000000,
		scale = 0.12,
		devProductId = 3520548038,
		imageId = "rbxassetid://99176084377684", -- Placeholder
	},
	{
		id = "Binary",
		displayName = "Binary",
		order = 14,
		collectRate = 100000,
		price = 10000000000,
		scale = 0.12,
		devProductId = 3520548279,
		imageId = "rbxassetid://116950365028328", -- Placeholder
	},
	{
		id = "Cache",
		displayName = "Cache",
		order = 15,
		collectRate = 250000,
		price = 100000000000,
		scale = 0.14,
		devProductId = 3520548467,
		imageId = "rbxassetid://84073230608709", -- Placeholder
	},
	{
		id = "Blaze",
		displayName = "Blaze",
		order = 16,
		collectRate = 500000,
		price = 1000000000000,
		scale = 0.14,
		devProductId = 3520548669,
		imageId = "rbxassetid://119994648947152", -- Placeholder
	},
	{
		id = "Syntax",
		displayName = "Syntax",
		order = 17,
		collectRate = 1000000,
		price = 10000000000000,
		scale = 0.15,
		devProductId = 3520548807,
		imageId = "rbxassetid://97988543408129", -- Placeholder
	},
	{
		id = "Orbit",
		displayName = "Orbit",
		order = 18,
		collectRate = 2500000,
		price = 100000000000000,
		scale = 0.15,
		devProductId = 3520548933,
		imageId = "rbxassetid://128163977778265", -- Placeholder
	},
}


-- Helper: Get bot by id
function BotData.GetById(botId)
	for _, bot in ipairs(BotData.Bots) do
		if bot.id == botId then
			return bot
		end
	end
	return nil
end

-- Helper: Get all bots sorted by order
function BotData.GetAllSorted()
	local sorted = {}
	for _, bot in ipairs(BotData.Bots) do
		table.insert(sorted, bot)
	end
	table.sort(sorted, function(a, b)
		return a.order < b.order
	end)
	return sorted
end

return BotData
