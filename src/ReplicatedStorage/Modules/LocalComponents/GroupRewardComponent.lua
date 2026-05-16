-- ReplicatedStorage/Modules/LocalComponents/GroupRewardComponent.lua
-- Client-side component for group reward functionality
-- Clones GroupModel to player's base and handles claim interaction

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

local GroupRewardComponent = {}
GroupRewardComponent.__index = GroupRewardComponent

function GroupRewardComponent.new(playerClient)
	local self = setmetatable({}, GroupRewardComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}
	
	-- References
	self.groupModel = nil  -- Cloned model instance
	self.baseNumber = nil
	
	-- State
	self.claimed = false

	self:Initialize()
	return self
end

function GroupRewardComponent:Initialize()
	-- Listen for claim result from server
	local resultConn = RemoteService:Connect(RemoteDefinitions.Events.GROUP_REWARD_RESULT, function(data)
		self:OnClaimResult(data)
	end)
	if resultConn then
		table.insert(self.connections, resultConn)
	end
	
	print("[GroupRewardComponent] Initialized")
end

-- Called when initial data is synced from server
function GroupRewardComponent:OnInitialDataSynced(data)
	self.baseNumber = data.baseNumber
	self.claimed = data.groupRewardClaimed or false
	
	-- Only spawn the model if not already claimed
	if not self.claimed then
		self:SpawnGroupModel()
	else
		print("[GroupRewardComponent] Reward already claimed, skipping model spawn")
	end
end

-- Spawn the GroupModel at the player's base
function GroupRewardComponent:SpawnGroupModel()
	if not self.baseNumber then
		warn("[GroupRewardComponent] No base number assigned")
		return
	end
	
	-- Get the GroupModel template
	local groupModelTemplate = ReplicatedStorage:FindFirstChild("GroupModel")
	if not groupModelTemplate then
		warn("[GroupRewardComponent] GroupModel not found in ReplicatedStorage")
		return
	end
	
	-- Find the GroupSpawnPoint in the player's base
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		warn("[GroupRewardComponent] Bases folder not found")
		return
	end
	
	local base = basesFolder:FindFirstChild("Base" .. self.baseNumber)
	if not base then
		warn("[GroupRewardComponent] Base not found:", self.baseNumber)
		return
	end
	
	local spawnPoint = base:FindFirstChild("GroupSpawnPoint")
	if not spawnPoint then
		warn("[GroupRewardComponent] GroupSpawnPoint not found in base")
		return
	end
	
	-- Clone and position the model
	self.groupModel = groupModelTemplate:Clone()
	self.groupModel.Name = "GroupModel_" .. self.player.UserId
	
	-- Position at the spawn point
	if self.groupModel.PrimaryPart then
		self.groupModel:SetPrimaryPartCFrame(spawnPoint.CFrame)
	else
		-- If no primary part, move all parts relative to spawn point
		local basePart = self.groupModel:FindFirstChild("base")
		if basePart then
			local offset = spawnPoint.Position - basePart.Position
			for _, part in pairs(self.groupModel:GetDescendants()) do
				if part:IsA("BasePart") then
					part.Position = part.Position + offset
				end
			end
		end
	end
	
	-- Parent to workspace (client-only, won't replicate)
	self.groupModel.Parent = Workspace
	
	-- Connect to ProximityPrompt
	local chip = self.groupModel:FindFirstChild("Chip")
	if chip then
		local prompt = chip:FindFirstChild("ProximityPrompt")
		if prompt then
			local promptConn = prompt.Triggered:Connect(function()
				self:OnPromptTriggered()
			end)
			table.insert(self.connections, promptConn)
		end
	end
	
	print("[GroupRewardComponent] GroupModel spawned at base", self.baseNumber)
end

-- Handle ProximityPrompt triggered
function GroupRewardComponent:OnPromptTriggered()
	if self.claimed then
		return
	end
	
	-- Fire request to server
	RemoteService:FireServer(RemoteDefinitions.Events.CLAIM_GROUP_REWARD)
	print("[GroupRewardComponent] Claim request sent to server")
end

-- Handle claim result from server
function GroupRewardComponent:OnClaimResult(data)
	if not data then return end
	
	local notificationComp = self.playerClient:GetComponent("Notification")
	
	if data.success then
		-- Mark as claimed
		self.claimed = true
		
		-- Show success notification
		if notificationComp then
			notificationComp:ShowToast("You claimed a free Chip bot!", "success")
		end
		
		-- Destroy the model with a nice effect (optional: could add particles)
		if self.groupModel then
			self.groupModel:Destroy()
			self.groupModel = nil
		end
		
		print("[GroupRewardComponent] Reward claimed successfully!")
		
	elseif data.reason == "not_in_group" then
		-- Not in group
		if notificationComp then
			notificationComp:ShowToast("Join our group first! (Link in description)", "warning")
		end
		print("[GroupRewardComponent] Player not in group")
		
	elseif data.reason == "already_claimed" then
		-- Already claimed (edge case)
		self.claimed = true
		if self.groupModel then
			self.groupModel:Destroy()
			self.groupModel = nil
		end
		if notificationComp then
			notificationComp:ShowToast("You already claimed this reward!", "info")
		end
		print("[GroupRewardComponent] Reward already claimed")
	end
end

function GroupRewardComponent:Cleanup()
	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}
	
	-- Destroy the cloned model
	if self.groupModel then
		self.groupModel:Destroy()
		self.groupModel = nil
	end
	
	print("[GroupRewardComponent] Cleaned up")
end

return GroupRewardComponent
