-- ReplicatedStorage/Shared/MoneyFormatter.lua
-- Formats large numbers into readable strings with suffixes

local MoneyFormatter = {}

-- Threshold before abbreviation kicks in (10 million = 8 digits)
local ABBREVIATION_THRESHOLD = 1e7

local SUFFIXES = {
	{ threshold = 1e15, divisor = 1e15, suffix = "Q" },   -- Quadrillion
	{ threshold = 1e12, divisor = 1e12, suffix = "T" },   -- Trillion
	{ threshold = 1e9,  divisor = 1e9,  suffix = "B" },   -- Billion
	{ threshold = 1e7,  divisor = 1e6,  suffix = "M" },   -- Million (starts at 10M, divides by 1M)
}

-- Add commas to a number string
local function addCommas(numStr)
	local result = ""
	local count = 0
	
	for i = #numStr, 1, -1 do
		count = count + 1
		result = numStr:sub(i, i) .. result
		if count % 3 == 0 and i > 1 then
			result = "," .. result
		end
	end
	
	return result
end

-- Format number with custom prefix
function MoneyFormatter.FormatWithPrefix(amount, prefix)
	prefix = prefix or ""
	
	-- Under 10M: show full number with commas
	if amount < ABBREVIATION_THRESHOLD then
		return prefix .. addCommas(tostring(math.floor(amount)))
	end
	
	-- 10M+: use suffixes with more precision
	for _, data in ipairs(SUFFIXES) do
		if amount >= data.threshold then
			local value = amount / data.divisor
			
			-- Show more precision based on size
			if value >= 1000 then
				-- 1,000+ of this suffix (e.g., 1,234.5M)
				local wholePart = math.floor(value)
				local decimal = value - wholePart
				if decimal > 0.05 then
					return prefix .. addCommas(tostring(wholePart)) .. string.format(".%d", math.floor(decimal * 10)) .. data.suffix
				else
					return prefix .. addCommas(tostring(wholePart)) .. data.suffix
				end
			elseif value >= 100 then
				-- 100-999 of this suffix (e.g., 123.45M)
				return prefix .. string.format("%.2f", value) .. data.suffix
			elseif value >= 10 then
				-- 10-99 of this suffix (e.g., 12.34M)
				return prefix .. string.format("%.2f", value) .. data.suffix
			else
				-- 1-9 of this suffix (e.g., 1.234M) - shouldn't happen with 10M threshold
				return prefix .. string.format("%.2f", value) .. data.suffix
			end
		end
	end
	
	return prefix .. addCommas(tostring(math.floor(amount)))
end

-- Format with default "$" prefix
function MoneyFormatter.Format(amount)
	return MoneyFormatter.FormatWithPrefix(amount, "$")
end

-- Format without any prefix
function MoneyFormatter.FormatNoPrefix(amount)
	return MoneyFormatter.FormatWithPrefix(amount, "")
end

-- Compact format for UI with limited space (abbreviates at 1K+)
function MoneyFormatter.FormatCompact(amount, prefix)
	prefix = prefix or ""
	
	-- Under 1K: show raw number
	if amount < 1000 then
		return prefix .. tostring(math.floor(amount))
	end
	
	-- Compact suffixes starting at 1K
	local compactSuffixes = {
		{ threshold = 1e15, divisor = 1e15, suffix = "Q" },  -- Quadrillion
		{ threshold = 1e12, divisor = 1e12, suffix = "T" },  -- Trillion
		{ threshold = 1e9,  divisor = 1e9,  suffix = "B" },  -- Billion
		{ threshold = 1e6,  divisor = 1e6,  suffix = "M" },  -- Million
		{ threshold = 1e3,  divisor = 1e3,  suffix = "K" },  -- Thousand
	}
	
	for _, data in ipairs(compactSuffixes) do
		if amount >= data.threshold then
			local value = amount / data.divisor
			
			-- Show 1 decimal place if under 10, otherwise whole number
			if value < 10 then
				return prefix .. string.format("%.1f", value) .. data.suffix
			else
				return prefix .. tostring(math.floor(value)) .. data.suffix
			end
		end
	end
	
	return prefix .. tostring(math.floor(amount))
end

return MoneyFormatter
