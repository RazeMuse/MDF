-- StealBot/Client.lua
-- Handles client-side logic for the steal tool:
-- - Enemy base detection
-- - Hold-to-connect input
-- - Progress UI
-- - Remote event communication

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- Modules
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local NotificationComponent = require(ReplicatedStorage.Modules.LocalComponents.NotificationComponent)

-- UI
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local mainGui = playerGui:WaitForChild("MainGUI")
local circleFrame = mainGui:WaitForChild("Circle")
local CircleHandler = require(circleFrame:WaitForChild("CircleHandler"))

-- Tool reference
local tool = script.Parent

-- Configuration
local HOLD_DURATION = 2.5 -- seconds to hold for connection
local MAX_BASES = 8
local BASE_CHECK_INTERVAL = 0.1 -- seconds between base checks (throttle)

-- State
local isEquipped = false
local isInEnemyBase = false
local currentEnemyBaseNumber = nil
local isHolding = false
local holdStartTime = 0
local isConnected = false
local totalStolen = 0
local lastBaseCheck = 0 -- throttle timer for base detection

-- Notification state
local promptToastId = nil
local notificationComponent = nil

-- ==================== HELPER FUNCTIONS ====================

-- Get NotificationComponent singleton instance
local function getNotificationComponent()
	if notificationComponent then return notificationComponent end
	
	notificationComponent = NotificationComponent.GetInstance()
	return notificationComponent
end

-- Get the player's own base number (from attribute set by PlayerClient)
local function getMyBaseNumber()
	local baseNum = player:GetAttribute("BaseNumber")
	return baseNum
end

-- Check if a position is inside a part's XZ bounds (ignores Y for floor zones)
local function isPositionInPart(position, part)
	local cf = part.CFrame
	local size = part.Size
	local localPos = cf:PointToObjectSpace(position)
	
	local inX = math.abs(localPos.X) <= size.X / 2
	-- Skip Y check - PlacementZones are thin floor parts
	local inZ = math.abs(localPos.Z) <= size.Z / 2
	
	return inX and inZ
end

-- Get which base the player is currently standing in (if any)
local function getBasePlayerIsIn()
	local character = player.Character
	if not character then return nil end
	
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not rootPart then return nil end
	
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then return nil end
	
	-- Check each base's PlacementZone
	for baseNumber = 1, MAX_BASES do
		local baseModel = basesFolder:FindFirstChild("Base" .. baseNumber)
		if baseModel then
			local zone = baseModel:FindFirstChild("PlacementZone")
			if zone then
				local isInside = isPositionInPart(rootPart.Position, zone)
				if isInside then
					return baseNumber
				end
			end
		end
	end
	
	return nil
end

-- Check if current base is an enemy base
local function checkEnemyBase()
	local myBase = getMyBaseNumber()
	local currentBase = getBasePlayerIsIn()
	
	-- If we don't know our own base yet, can't determine enemy status
	if not myBase then
		isInEnemyBase = false
		currentEnemyBaseNumber = nil
		return false
	end
	
	if currentBase and currentBase ~= myBase then
		isInEnemyBase = true
		currentEnemyBaseNumber = currentBase
	else
		isInEnemyBase = false
		currentEnemyBaseNumber = nil
	end
	
	return isInEnemyBase
end

-- Check if the current enemy base has items (cubes) placed
local function enemyBaseHasItems()
	if not currentEnemyBaseNumber then return false end
	
	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then return false end
	
	local baseModel = basesFolder:FindFirstChild("Base" .. currentEnemyBaseNumber)
	if not baseModel then return false end
	
	local placedItems = baseModel:FindFirstChild("PlacedItems")
	if not placedItems then return false end
	
	return #placedItems:GetChildren() > 0
end

-- ==================== NOTIFICATION FUNCTIONS ====================

-- Update prompt toast based on current state
local function updatePrompt()
	local nc = getNotificationComponent()
	if not nc or not promptToastId then return end
	
	local myBase = getMyBaseNumber()
	
	if isConnected then
		nc:UpdateToast(promptToastId, "Stealing data... +" .. tostring(totalStolen))
	elseif not myBase then
		nc:UpdateToast(promptToastId, "Initializing...")
	elseif isInEnemyBase then
		if enemyBaseHasItems() then
			nc:UpdateToast(promptToastId, "Hold [Click] to connect")
		else
			nc:UpdateToast(promptToastId, "Base is empty")
		end
	else
		nc:UpdateToast(promptToastId, "Use in enemy base")
	end
end

-- ==================== CONNECTION HANDLERS ====================

-- Called when connection is established
local function onConnectionMade(data)
	isConnected = true
	totalStolen = 0
	CircleHandler:Hide()
	
	-- Replace gray info toast with green success toast
	local nc = getNotificationComponent()
	if nc and promptToastId then
		nc:HideToast(promptToastId, true)
		promptToastId = nc:ShowToast("Stealing data... +0", "success", { persistent = true, slot = "attacker" })
	end
	
	print("[StealBot] Connection established to", data.defenderName)
end

-- Called when connection is broken
local function onConnectionBroken(data)
	print("[StealBot DEBUG] onConnectionBroken called with data:", data)
	print("[StealBot DEBUG] data.reason:", data.reason, "data.isDefender:", data.isDefender)
	
	-- Ignore defender notifications - these don't affect our attack state
	if data.isDefender then
		print("[StealBot DEBUG] Ignoring - isDefender is true")
		return
	end
	
	print("[StealBot DEBUG] Processing connection broken, setting isConnected = false")
	isConnected = false
	isHolding = false
	isHolding = false
	CircleHandler:Cancel()
	CircleHandler:Hide()
	
	-- Show notification for fling cooldown
	if data.reason == "fling_cooldown" then
		local remaining = data.cooldownRemaining or 5
		local nc = getNotificationComponent()
		if nc then
			nc:ShowToast("Cannot steal for " .. remaining .. "s", "warning")
		end
	end
	
	-- Note: NotificationComponent handles other toasts via STEAL_CONNECTION_BROKEN event
	if data.totalStolen and data.totalStolen > 0 then
		print("[StealBot] Raid ended. Stole", data.totalStolen, "data. Reason:", data.reason)
	else
		print("[StealBot] Connection broken. Reason:", data.reason)
	end
	
	totalStolen = 0
	
	-- If still equipped, restore gray info toast
	if isEquipped then
		local nc = getNotificationComponent()
		if nc and promptToastId then
			nc:HideToast(promptToastId, true)
		end
		if nc then
			promptToastId = nc:ShowToast("Use in enemy base", "info", { persistent = true, slot = "attacker" })
			checkEnemyBase()
			updatePrompt()
		end
	end
end

-- Called when steal update received
local function onStealUpdate(data)
	-- Ignore defender notifications - these don't affect our attack state
	if data.isDefender then
		return
	end
	
	totalStolen = data.stolen or 0
	updatePrompt()
end

-- ==================== INPUT HANDLERS ====================

-- Start holding
local function startHold()
	-- Block if not equipped, not in enemy base, already connected, or base number unknown
	if not isEquipped or not isInEnemyBase or isConnected then return end
	if not getMyBaseNumber() then return end
	
	-- Check fling cooldown (set by server when player is flung)
	local cooldownExpiry = player:GetAttribute("FlingCooldownExpiry")
	if cooldownExpiry and tick() < cooldownExpiry then
		local remaining = math.ceil(cooldownExpiry - tick())
		local nc = getNotificationComponent()
		if nc then
			nc:ShowToast("Cannot steal for " .. remaining .. "s", "warning")
		end
		return
	end
	
	-- Check if enemy base has items
	if not enemyBaseHasItems() then
		local nc = getNotificationComponent()
		if nc then
			nc:ShowToast("Base is empty", "warning")
		end
		return
	end
	
	isHolding = true
	holdStartTime = tick()
	
	-- Show and start progress
	CircleHandler:Show()
	CircleHandler:StartProgress(HOLD_DURATION)
end

-- Stop holding
local function stopHold()
	if not isHolding then return end
	
	isHolding = false
	CircleHandler:Cancel()
	CircleHandler:Hide()
end

-- Check if hold is complete
local function checkHoldComplete()
	if not isHolding or isConnected then return end
	
	local elapsed = tick() - holdStartTime
	if elapsed >= HOLD_DURATION then
		-- Hold complete, request connection
		isHolding = false
		CircleHandler:Hide()
		
		-- Fire remote to server
		RemoteService:FireServer(RemoteDefinitions.Events.STEAL_START)
		print("[StealBot] Requesting connection...")
	end
end

-- ==================== TOOL EVENTS ====================

tool.Equipped:Connect(function()
	isEquipped = true
	isConnected = false
	totalStolen = 0
	
	-- Show persistent toast
	local nc = getNotificationComponent()
	if nc then
		promptToastId = nc:ShowToast("Use in enemy base", "info", { persistent = true, slot = "attacker" })
	end
	
	-- Initial check
	checkEnemyBase()
	updatePrompt()
	
	print("[StealBot] Equipped")
end)

tool.Unequipped:Connect(function()
	isEquipped = false
	isHolding = false
	
	-- Hide toast
	local nc = getNotificationComponent()
	if nc and promptToastId then
		nc:HideToast(promptToastId)
		promptToastId = nil
	end
	
	CircleHandler:Cancel()
	CircleHandler:Hide()
	
	-- If connected, tell server to stop
	if isConnected then
		RemoteService:FireServer(RemoteDefinitions.Events.STEAL_STOP)
		isConnected = false
	end
	
	print("[StealBot] Unequipped")
end)

-- ==================== INPUT CONNECTIONS ====================

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if not isEquipped then return end
	
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		startHold()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		stopHold()
	end
end)

-- ==================== UPDATE LOOP ====================

RunService.Heartbeat:Connect(function()
	if not isEquipped then return end
	
	-- Throttle base detection checks
	local now = tick()
	if now - lastBaseCheck >= BASE_CHECK_INTERVAL then
		lastBaseCheck = now
		
		-- Check enemy base status
		local wasInEnemyBase = isInEnemyBase
		checkEnemyBase()
		
		-- If state changed, update prompt
		if wasInEnemyBase ~= isInEnemyBase then
			updatePrompt()
			
			-- If left enemy base while holding, cancel
			if not isInEnemyBase and isHolding then
				stopHold()
			end
		end
	end
	
	-- Check if hold is complete (runs every frame for smooth UI)
	if isHolding then
		checkHoldComplete()
	end
end)

-- ==================== REMOTE CONNECTIONS ====================

RemoteService:Connect(RemoteDefinitions.Events.STEAL_CONNECTION_MADE, onConnectionMade)
RemoteService:Connect(RemoteDefinitions.Events.STEAL_CONNECTION_BROKEN, onConnectionBroken)
RemoteService:Connect(RemoteDefinitions.Events.STEAL_UPDATE, onStealUpdate)

print("[StealBot Client] Initialized")
