-- ServerScriptService/Systems/AdminCommands.lua
-- Admin chat commands for testing and management
-- This module auto-initializes when required

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
local ProfileTemplate = require(ServerScriptService.Data.ProfileTemplate)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)

-- === ADMIN CONFIGURATION ===
-- Add your UserId here to have admin access in production
local ADMIN_IDS = {
	-- Add admin UserIds here, e.g.:
	-- 123456789,
}

-- === HELPER FUNCTIONS ===

local function isAdmin(player)
	-- In Studio, everyone is admin for testing
	if RunService:IsStudio() then
		return true
	end
	
	-- In production, check ADMIN_IDS
	for _, adminId in ipairs(ADMIN_IDS) do
		if player.UserId == adminId then
			return true
		end
	end
	
	return false
end

local function findPlayer(searchName)
	if not searchName then
		return nil
	end
	
	local lowerName = searchName:lower()
	
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Name:lower():sub(1, #lowerName) == lowerName then
			return player
		end
	end
	
	return nil
end


local function sendMessage(player, message)
	-- For now, just print to output. Could use a chat system later.
	print("[AdminCommands] -> " .. player.Name .. ": " .. message)
end

-- === COMMAND HANDLERS ===

local function handleGiveMoney(admin, args)
	-- Usage: /givemoney Amount (gives to self) or /givemoney PlayerName Amount
	if #args < 1 then
		sendMessage(admin, "Usage: /givemoney Amount OR /givemoney PlayerName Amount")
		return
	end
	
	local targetPlayer
	local amount
	
	-- Check if first arg is a number (giving to self) or player name
	if tonumber(args[1]) then
		targetPlayer = admin
		amount = tonumber(args[1])
	elseif #args >= 2 then
		targetPlayer = findPlayer(args[1])
		amount = tonumber(args[2])
	else
		sendMessage(admin, "Usage: /givemoney Amount OR /givemoney PlayerName Amount")
		return
	end
	
	if not amount then
		sendMessage(admin, "Invalid amount")
		return
	end
	
	if not targetPlayer then
		sendMessage(admin, "Player not found: " .. args[1])
		return
	end
	
	local playerServer = PlayerServerManager.GetPlayerServer(targetPlayer)
	if not playerServer then
		sendMessage(admin, "PlayerServer not found for: " .. targetPlayer.Name)
		return
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		sendMessage(admin, "Profile not loaded for: " .. targetPlayer.Name)
		return
	end
	
	local profileData = profileComponent:GetProfileDataRef()
	if not profileData then
		sendMessage(admin, "Profile data not found for: " .. targetPlayer.Name)
		return
	end
	
	-- Update money
	profileData.money = profileData.money + amount
	
	-- Sync to client
	RemoteService:FireClient(targetPlayer, RemoteDefinitions.Events.MONEY_UPDATE, profileData.money)
	
	sendMessage(admin, "Gave $" .. amount .. " to " .. targetPlayer.Name .. " (new total: $" .. profileData.money .. ")")
end

local function handleSetMoney(admin, args)
	-- Usage: /setmoney Amount (sets self) or /setmoney PlayerName Amount
	if #args < 1 then
		sendMessage(admin, "Usage: /setmoney Amount OR /setmoney PlayerName Amount")
		return
	end
	
	local targetPlayer
	local amount
	
	-- Check if first arg is a number (setting self) or player name
	if tonumber(args[1]) then
		targetPlayer = admin
		amount = tonumber(args[1])
	elseif #args >= 2 then
		targetPlayer = findPlayer(args[1])
		amount = tonumber(args[2])
	else
		sendMessage(admin, "Usage: /setmoney Amount OR /setmoney PlayerName Amount")
		return
	end
	
	if not amount then
		sendMessage(admin, "Invalid amount")
		return
	end
	
	if not targetPlayer then
		sendMessage(admin, "Player not found: " .. args[1])
		return
	end
	
	local playerServer = PlayerServerManager.GetPlayerServer(targetPlayer)
	if not playerServer then
		sendMessage(admin, "PlayerServer not found for: " .. targetPlayer.Name)
		return
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		sendMessage(admin, "Profile not loaded for: " .. targetPlayer.Name)
		return
	end
	
	local profileData = profileComponent:GetProfileDataRef()
	if not profileData then
		sendMessage(admin, "Profile data not found for: " .. targetPlayer.Name)
		return
	end
	
	-- Set money
	profileData.money = amount
	
	-- Sync to client
	RemoteService:FireClient(targetPlayer, RemoteDefinitions.Events.MONEY_UPDATE, profileData.money)
	
	sendMessage(admin, "Set " .. targetPlayer.Name .. "'s money to $" .. profileData.money)
	sendMessage(admin, "Set " .. targetPlayer.Name .. "'s money to $" .. profileData.money)
end

local function handleResetProfile(admin, args)
	-- Usage: /resetprofile (resets self) or /resetprofile PlayerName
	local targetPlayer
	
	if #args < 1 then
		targetPlayer = admin
	else
		targetPlayer = findPlayer(args[1])
	end
	
	if not targetPlayer then
		sendMessage(admin, "Player not found: " .. args[1])
		return
	end
	
	local playerServer = PlayerServerManager.GetPlayerServer(targetPlayer)
	if not playerServer then
		sendMessage(admin, "PlayerServer not found for: " .. targetPlayer.Name)
		return
	end
	
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		sendMessage(admin, "Profile not loaded for: " .. targetPlayer.Name)
		return
	end
	
	local profileData = profileComponent:GetProfileDataRef()
	if not profileData then
		sendMessage(admin, "Profile data not found for: " .. targetPlayer.Name)
		return
	end
	
	-- Reset to ProfileTemplate defaults
	for key, value in pairs(ProfileTemplate) do
		if type(value) == "table" then
			profileData[key] = profileComponent:DeepCopy(value)
		else
			profileData[key] = value
		end
	end
	
	-- Keep display name current
	profileData.displayName = targetPlayer.DisplayName
	
	-- Sync money to client
	RemoteService:FireClient(targetPlayer, RemoteDefinitions.Events.MONEY_UPDATE, profileData.money)
	
	sendMessage(admin, "Reset profile for " .. targetPlayer.Name .. " to defaults (money: $" .. profileData.money .. ")")
end

-- === COMMAND REGISTRY ===

local COMMANDS = {
	givemoney = handleGiveMoney,
	setmoney = handleSetMoney,
	resetprofile = handleResetProfile,
}

-- === CHAT LISTENER ===

local function onPlayerChatted(player, message)
	if not isAdmin(player) then
		return
	end
	
	-- Check if message starts with /
	if message:sub(1, 1) ~= "/" then
		return
	end
	
	-- Parse command and arguments
	local parts = message:sub(2):split(" ")
	local command = parts[1]:lower()
	local args = {}
	
	for i = 2, #parts do
		table.insert(args, parts[i])
	end
	
	-- Execute command if it exists
	local handler = COMMANDS[command]
	if handler then
		handler(player, args)
	end
end

-- Connect to all players
local function setupPlayer(player)
	player.Chatted:Connect(function(message)
		onPlayerChatted(player, message)
	end)
end

Players.PlayerAdded:Connect(setupPlayer)

-- Handle existing players
for _, player in ipairs(Players:GetPlayers()) do
	setupPlayer(player)
end

print("[AdminCommands] Initialized")

return {}
