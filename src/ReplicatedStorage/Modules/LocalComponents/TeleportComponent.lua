-- ReplicatedStorage/Modules/LocalComponents/TeleportComponent.lua
-- Handles topbar teleport buttons (Home, Shops)

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NotificationComponent = require(ReplicatedStorage.Modules.LocalComponents.NotificationComponent)

local TeleportComponent = {}
TeleportComponent.__index = TeleportComponent

-- Configuration
local TELEPORT_OFFSET = Vector3.new(0, 3, 0) -- Spawn slightly above ground

function TeleportComponent.new(playerClient)
	local self = setmetatable({}, TeleportComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- Cache teleport destinations
	self.destinations = {
		shops = nil,
	}

	-- Cache UI buttons
	self.buttons = {
		home = nil,
		shops = nil,
	}

	self:Initialize()
	return self
end

function TeleportComponent:Initialize()
	-- Cache teleport destination (unified shops teleport point)
	local shopsFolder = Workspace:WaitForChild("Shops")

	if shopsFolder then
		self.destinations.shops = shopsFolder:WaitForChild("TeleportPoint")
		if not self.destinations.shops then
			warn("[TeleportComponent] TeleportPoint not found in Shops folder")
		end
	else
		warn("[TeleportComponent] Shops folder not found in Workspace")
	end

	-- Cache and connect UI buttons (use WaitForChild for reliability)
	local playerGui = self.player:WaitForChild("PlayerGui")
	local mainGUI = playerGui:WaitForChild("MainGUI")
	
	if not mainGUI then
		warn("[TeleportComponent] MainGUI not found")
		return
	end
	
	local topBar = mainGUI:WaitForChild("TopBar")
	
	if not topBar then
		warn("[TeleportComponent] TopBar not found")
		return
	end

	self.buttons.home = topBar:WaitForChild("HomeButton")
	self.buttons.shops = topBar:WaitForChild("ShopsButton")

	-- Connect button events
	if self.buttons.home then
		local conn = self.buttons.home.Activated:Connect(function()
			self:TeleportHome()
		end)
		table.insert(self.connections, conn)
	else
		warn("[TeleportComponent] HomeButton not found")
	end

	if self.buttons.shops then
		local conn = self.buttons.shops.Activated:Connect(function()
			self:TeleportToShops()
		end)
		table.insert(self.connections, conn)
	else
		warn("[TeleportComponent] ShopsButton not found")
	end

	print("[TeleportComponent] Initialized")
end

-- Check if player is currently raiding (blocks teleport)
function TeleportComponent:IsRaidingCheck()
	if self.player:GetAttribute("IsRaiding") then
		local nc = NotificationComponent.GetInstance()
		if nc then
			nc:ShowToast("Cannot teleport while stealing", "warning")
		end
		return true
	end
	return false
end

-- Teleport character to a CFrame position
function TeleportComponent:TeleportTo(targetCFrame)
	local character = self.player.Character
	if not character then
		warn("[TeleportComponent] No character to teleport")
		return false
	end

	local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoidRootPart then
		warn("[TeleportComponent] No HumanoidRootPart found")
		return false
	end

	-- Apply offset and teleport
	humanoidRootPart.CFrame = targetCFrame + TELEPORT_OFFSET
	return true
end

-- Teleport to player's home base
function TeleportComponent:TeleportHome()
	-- Block teleport while raiding
	if self:IsRaidingCheck() then return end
	
	local baseNumber = self.playerClient:GetBaseNumber()
	if not baseNumber then
		warn("[TeleportComponent] Base number not set yet")
		return
	end

	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then
		warn("[TeleportComponent] Bases folder not found")
		return
	end

	local base = basesFolder:FindFirstChild("Base" .. baseNumber)
	if not base then
		warn("[TeleportComponent] Base not found:", "Base" .. baseNumber)
		return
	end

	local spawnPoint = base:WaitForChild("SpawnPoint")

	if self:TeleportTo(spawnPoint.CFrame) then
		print("[TeleportComponent] Teleported home to base", baseNumber)
	end
end

-- Teleport to Shops area
function TeleportComponent:TeleportToShops()
	-- Block teleport while raiding
	if self:IsRaidingCheck() then return end
	
	if not self.destinations.shops then
		warn("[TeleportComponent] Shops TeleportPoint not found")
		return
	end

	if self:TeleportTo(self.destinations.shops.CFrame) then
		print("[TeleportComponent] Teleported to Shops")
	end
end

function TeleportComponent:Cleanup()
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}
	print("[TeleportComponent] Cleaned up")
end

return TeleportComponent
