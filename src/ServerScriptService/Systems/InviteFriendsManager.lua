-- ServerScriptService/Systems/InviteFriendsManager.lua
-- Handles friend invite referral tracking and bonus calculation
-- Supports both online and offline referrer crediting

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local ProfileTemplate = require(ServerScriptService.Data.ProfileTemplate)
local ProfileStore = require(ServerScriptService.Data.ProfileStore)

-- Lazy load to avoid circular dependency
local PlayerServerManager

local InviteFriendsManager = {}

-- Configuration
local BONUS_PER_FRIEND = 0.05  -- 5% per friend
local PROFILE_STORE_NAME = "PlayerData_v1"
local PROFILE_STORE_SCOPE = "Production"

-- ProfileStore instance for offline updates
local offlineProfileStore

function InviteFriendsManager.Initialize()
	print("[InviteFriendsManager] Initializing...")
	
	-- Lazy load PlayerServerManager
	PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	
	-- Create ProfileStore instance for offline referrer updates
	offlineProfileStore = ProfileStore.New(PROFILE_STORE_NAME, ProfileTemplate, PROFILE_STORE_SCOPE)
	print("[InviteFriendsManager] ProfileStore instance created for offline updates")
	
	Players.PlayerAdded:Connect(function(player)
		print("[InviteFriendsManager] PlayerAdded event fired for:", player.Name, "(UserId:", player.UserId, ")")
		-- Defer to allow profile to load first
		task.delay(3, function()
			InviteFriendsManager.CheckReferral(player)
		end)
	end)
	
	-- Handle existing players (for Studio testing)
	local existingPlayers = Players:GetPlayers()
	if #existingPlayers > 0 then
		print("[InviteFriendsManager] Found", #existingPlayers, "existing players, checking referrals...")
		for _, player in ipairs(existingPlayers) do
			task.delay(3, function()
				InviteFriendsManager.CheckReferral(player)
			end)
		end
	end
	
	print("[InviteFriendsManager] Initialized successfully")
end

function InviteFriendsManager.CheckReferral(player)
	print("[InviteFriendsManager] CheckReferral called for:", player.Name)
	
	-- Validate player still exists
	if not player or not player.Parent then
		warn("[InviteFriendsManager] Player no longer valid, skipping referral check")
		return
	end
	
	local joinData = player:GetJoinData()
	local referrerId = joinData.ReferredByPlayerId
	
	print("[InviteFriendsManager] JoinData for", player.Name, "- ReferredByPlayerId:", referrerId or "nil")
	
	if not referrerId or referrerId == 0 then
		print("[InviteFriendsManager] No referrer for", player.Name, "- player did not join via invite")
		return
	end
	
	if referrerId == player.UserId then
		warn("[InviteFriendsManager] Self-referral detected for", player.Name, "- ignoring")
		return
	end
	
	print("[InviteFriendsManager] REFERRAL DETECTED!", player.Name, "(UserId:", player.UserId, ") was referred by UserId:", referrerId)
	
	-- Credit the referrer
	InviteFriendsManager.CreditReferrer(referrerId, player.UserId, player.Name)
end

function InviteFriendsManager.CreditReferrer(referrerId, newFriendId, newFriendName)
	print("[InviteFriendsManager] CreditReferrer called - ReferrerId:", referrerId, "NewFriendId:", newFriendId)
	
	-- Check if referrer is online
	local referrer = Players:GetPlayerByUserId(referrerId)
	
	if referrer then
		print("[InviteFriendsManager] Referrer is ONLINE:", referrer.Name)
		-- Referrer is online - update their profile directly
		local profile = InviteFriendsManager.GetPlayerProfile(referrer)
		if profile then
			local success = InviteFriendsManager.AddInvitedFriend(profile, newFriendId, referrer)
			if success then
				print("[InviteFriendsManager] SUCCESS - Online referrer", referrer.Name, "credited for inviting", newFriendName)
			end
		else
			warn("[InviteFriendsManager] Failed to get profile for online referrer:", referrer.Name)
		end
	else
		print("[InviteFriendsManager] Referrer is OFFLINE (UserId:", referrerId, ") - using ProfileStore")
		-- Referrer is offline - use ProfileStore GetAsync/SetAsync
		InviteFriendsManager.CreditOfflineReferrer(referrerId, newFriendId, newFriendName)
	end
end

function InviteFriendsManager.CreditOfflineReferrer(referrerId, newFriendId, newFriendName)
	print("[InviteFriendsManager] CreditOfflineReferrer called for referrerId:", referrerId)
	
	if not offlineProfileStore then
		warn("[InviteFriendsManager] ProfileStore not initialized, cannot credit offline referrer")
		return
	end
	
	-- Run in a separate thread to not block
	task.spawn(function()
		local profileKey = tostring(referrerId)
		print("[InviteFriendsManager] Loading offline profile with key:", profileKey)
		
		-- GetAsync returns a profile snapshot (not a session)
		local success, result = pcall(function()
			return offlineProfileStore:GetAsync(profileKey)
		end)
		
		if not success then
			warn("[InviteFriendsManager] GetAsync failed for offline referrer:", referrerId, "Error:", result)
			return
		end
		
		local profile = result
		if not profile then
			warn("[InviteFriendsManager] No profile found for offline referrer:", referrerId, "- they may be a new player")
			return
		end
		
		print("[InviteFriendsManager] Loaded offline profile for referrerId:", referrerId)
		
		-- Initialize invitedFriends if needed
		if not profile.Data.invitedFriends then
			profile.Data.invitedFriends = {}
			print("[InviteFriendsManager] Initialized invitedFriends array for offline referrer")
		end
		
		-- Check for duplicates
		for _, existingId in ipairs(profile.Data.invitedFriends) do
			if existingId == newFriendId then
				print("[InviteFriendsManager] Friend already credited for offline referrer, skipping")
				return
			end
		end
		
		-- Add the new friend
		table.insert(profile.Data.invitedFriends, newFriendId)
		print("[InviteFriendsManager] Added friend to offline profile. New total:", #profile.Data.invitedFriends)
		
		-- Save using SetAsync (works with GetAsync profiles)
		local saveSuccess, saveError = pcall(function()
			profile:SetAsync()
		end)
		
		if saveSuccess then
			print("[InviteFriendsManager] SUCCESS - Offline referrer (UserId:", referrerId, ") credited for inviting", newFriendName)
			print("[InviteFriendsManager] Offline referrer now has", #profile.Data.invitedFriends, "invited friends")
		else
			warn("[InviteFriendsManager] SetAsync failed for offline referrer:", referrerId, "Error:", saveError)
		end
	end)
end

function InviteFriendsManager.GetPlayerProfile(player)
	if not PlayerServerManager then 
		warn("[InviteFriendsManager] PlayerServerManager not loaded")
		return nil 
	end
	
	local playerServer = PlayerServerManager.GetPlayerServer(player)
	if not playerServer then 
		warn("[InviteFriendsManager] No PlayerServer found for:", player.Name)
		return nil 
	end
	
	local profileComponent = playerServer:GetComponent("ProfileComponent")
	if not profileComponent then 
		warn("[InviteFriendsManager] No ProfileComponent found for:", player.Name)
		return nil 
	end
	
	return profileComponent:GetProfileDataRef()
end

function InviteFriendsManager.AddInvitedFriend(profile, friendId, referrerPlayer)
	print("[InviteFriendsManager] AddInvitedFriend called - FriendId:", friendId)
	
	-- Initialize invitedFriends if needed
	if not profile.invitedFriends then
		profile.invitedFriends = {}
		print("[InviteFriendsManager] Initialized invitedFriends array")
	end
	
	-- Check if already in list (avoid duplicates)
	for _, existingId in ipairs(profile.invitedFriends) do
		if existingId == friendId then
			print("[InviteFriendsManager] Friend", friendId, "already credited, skipping duplicate")
			return false
		end
	end
	
	-- Add to list
	table.insert(profile.invitedFriends, friendId)
	
	local newTotal = #profile.invitedFriends
	local bonusPercent = newTotal * BONUS_PER_FRIEND * 100
	
	print("[InviteFriendsManager] Friend added! Total invited friends:", newTotal, "Bonus:", bonusPercent .. "%")
	
	-- Notify client of updated bonus
	if referrerPlayer then
		print("[InviteFriendsManager] Sending FRIENDS_BONUS_UPDATE to client:", referrerPlayer.Name)
		RemoteService:FireClient(referrerPlayer, RemoteDefinitions.Events.FRIENDS_BONUS_UPDATE, {
			friendCount = newTotal,
			bonusPercent = bonusPercent,
		})
	end
	
	return true
end

-- Helper to calculate bonus multiplier (used by DataFarmComponent)
function InviteFriendsManager.GetBonusMultiplier(profile)
	local friendCount = profile.invitedFriends and #profile.invitedFriends or 0
	return 1 + (friendCount * BONUS_PER_FRIEND)
end

-- Helper to get bonus percentage (for UI display)
function InviteFriendsManager.GetBonusPercent(profile)
	local friendCount = profile.invitedFriends and #profile.invitedFriends or 0
	return friendCount * BONUS_PER_FRIEND * 100
end

return InviteFriendsManager
