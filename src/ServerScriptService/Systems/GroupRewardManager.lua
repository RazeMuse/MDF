-- ServerScriptService/Systems/GroupRewardManager.lua
-- Handles group reward claim requests from clients
-- Verifies group membership and awards the free Chip bot

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

-- Lazy load to avoid circular dependency
local PlayerServerManager

local GroupRewardManager = {}

-- Configuration
local GROUP_ID = 750527201
local REWARD_BOT_ID = "Chip"

-- Get PlayerServerManager (lazy load)
local function getPlayerServerManager()
	if not PlayerServerManager then
		PlayerServerManager = require(ServerScriptService.Systems.PlayerServerManager)
	end
	return PlayerServerManager
end

-- Get PlayerServer for a player
local function getPlayerServer(player)
	local psm = getPlayerServerManager()
	return psm.GetPlayerServer(player)
end

-- Grant tool to player's backpack
local function grantTool(player, itemType, itemId, uuid, inventoryComponent)
	local backpack = player:FindFirstChild("Backpack")
	if not backpack then
		warn("[GroupRewardManager] Backpack not found for", player.Name)
		return false
	end
	
	-- Use InventoryComponent:CreateTool to create the tool with visual mesh
	local newTool = inventoryComponent:CreateTool(itemType, itemId, uuid)
	if not newTool then
		warn("[GroupRewardManager] Failed to create tool for", itemType, itemId)
		return false
	end
	
	-- Parent to backpack
	newTool.Parent = backpack
	
	print("[GroupRewardManager] Granted", newTool.Name, "to", player.Name)
	return true
end

-- Handle claim request from client
function GroupRewardManager:HandleClaimRequest(player)
	print("[GroupRewardManager] Claim request from:", player.Name)
	
	-- Get player server
	local playerServer = getPlayerServer(player)
	if not playerServer then
		warn("[GroupRewardManager] PlayerServer not found for:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "profile_not_loaded"
		})
		return
	end
	
	-- Get profile component
	local profileComponent = playerServer:GetComponent("Profile")
	if not profileComponent or not profileComponent:IsLoaded() then
		warn("[GroupRewardManager] Profile not loaded for:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "profile_not_loaded"
		})
		return
	end
	
	local profileData = profileComponent:GetProfileDataRef()
	if not profileData then
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "profile_not_loaded"
		})
		return
	end
	
	-- Check if already claimed
	if profileData.groupRewardClaimed then
		print("[GroupRewardManager] Already claimed by:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "already_claimed"
		})
		return
	end
	
	-- Check group membership
	local inGroup = false
	local success, err = pcall(function()
		inGroup = player:IsInGroup(GROUP_ID)
	end)
	
	if not success then
		warn("[GroupRewardManager] Error checking group membership:", err)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "error"
		})
		return
	end
	
	if not inGroup then
		print("[GroupRewardManager] Player not in group:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "not_in_group"
		})
		return
	end
	
	-- Player is in group - award the reward!
	
	-- Get inventory component
	local inventoryComponent = playerServer:GetComponent("Inventory")
	if not inventoryComponent then
		warn("[GroupRewardManager] Inventory component not found for:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "error"
		})
		return
	end
	
	-- Add the Chip bot to inventory (uses InventoryComponent for proper save)
	local uuid = inventoryComponent:AddItem("bot", REWARD_BOT_ID)
	if not uuid then
		warn("[GroupRewardManager] Failed to add item to inventory for:", player.Name)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "error"
		})
		return
	end
	
	-- Grant tool to player's backpack
	local toolGranted = grantTool(player, "bot", REWARD_BOT_ID, uuid, inventoryComponent)
	if not toolGranted then
		-- Remove from inventory if tool grant failed
		inventoryComponent:RemoveItem("bot", uuid)
		RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
			success = false,
			reason = "error"
		})
		return
	end
	
	-- Mark as claimed
	profileData.groupRewardClaimed = true
	
	print("[GroupRewardManager] Reward claimed successfully by:", player.Name, "- UUID:", uuid)
	
	-- Send success response
	RemoteService:FireClient(player, RemoteDefinitions.Events.GROUP_REWARD_RESULT, {
		success = true,
		botId = REWARD_BOT_ID,
		uuid = uuid
	})
end

-- Initialize the manager
function GroupRewardManager:Initialize()
	-- Listen for claim requests
	RemoteService:Connect(RemoteDefinitions.Events.CLAIM_GROUP_REWARD, function(player)
		self:HandleClaimRequest(player)
	end)
	
	print("[GroupRewardManager] Initialized with group ID:", GROUP_ID)
end

-- Auto-initialize
GroupRewardManager:Initialize()

return GroupRewardManager
