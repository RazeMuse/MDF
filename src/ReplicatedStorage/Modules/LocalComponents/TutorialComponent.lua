-- ReplicatedStorage/Modules/LocalComponents/TutorialComponent.lua
-- Guides new players through the core game loop: buy bot -> buy cube -> place items

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local BotData = require(ReplicatedStorage.Shared.BotData)
local CubeData = require(ReplicatedStorage.Shared.CubeData)

local TutorialComponent = {}
TutorialComponent.__index = TutorialComponent

-- Beam Configuration
local BEAM_COLOR = Color3.fromRGB(0, 255, 127)
local BEAM_WIDTH = 2
local BEAM_TRANSPARENCY = 0.3
local BEAM_TEXTURE = "rbxassetid://10716061836"  -- Arrow texture pointing along beam
local BEAM_TEXTURE_MODE = Enum.TextureMode.Wrap
local BEAM_TEXTURE_SPEED = 2
local BEAM_TEXTURE_LENGTH = 1
local BEAM_LIGHT_EMISSION = 1

local ARROW_BOB_INFO = TweenInfo.new(
	0.5,
	Enum.EasingStyle.Sine,
	Enum.EasingDirection.InOut,
	-1,  -- Infinite repeat
	true -- Reverse (ping-pong)
)

-- Tutorial messages
local TUTORIAL_MESSAGES = {
	[1] = "Get yourself a bot!",
	[2] = "Get yourself a cube!",
	[3] = "Place items in your base to start generating!",
}

function TutorialComponent.new(playerClient)
	local self = setmetatable({}, TutorialComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}

	-- Tutorial state
	self.currentStep = nil  -- 1, 2, 3, or nil (not active/completed)
	self.isActive = false
	self.hasBotInInventory = false
	self.hasCubeInInventory = false
	self.hasBotPlaced = false
	self.hasCubePlaced = false

	-- Beam references
	self.beam = nil
	self.beamAttachment0 = nil  -- On player
	self.beamAttachment1 = nil  -- On target
	self.beamUpdateConnection = nil

	-- Arrow references
	self.itemArrow = nil
	self.arrowTween = nil
	
	-- Notification reference
	self.tutorialToastId = nil

	-- Workspace references (cached)
	self.botsStallTarget = nil
	self.cubesStallTarget = nil
	self.playerBase = nil

	self:Initialize()
	return self
end

function TutorialComponent:Initialize()
	-- Cache workspace references
	local shops = Workspace:WaitForChild("Shops", 5)
	if shops then
		local botsStall = shops:FindFirstChild("BotsStall")
		if botsStall then
			self.botsStallTarget = botsStall:FindFirstChild("PartWithPrompt")
		end

		local cubesStall = shops:FindFirstChild("CubesStall")
		if cubesStall then
			self.cubesStallTarget = cubesStall:FindFirstChild("PartWithPrompt")
		end
	end

	-- Listen for tutorial init from server
	self:ConnectRemote(RemoteDefinitions.Events.TUTORIAL_INIT, function(data)
		self:OnTutorialInit(data)
	end)

	-- Listen for purchase results to advance tutorial
	self:ConnectRemote(RemoteDefinitions.Events.PURCHASE_RESULT, function(result)
		self:OnPurchaseResult(result)
	end)

	-- Listen for placement results to detect completion
	self:ConnectRemote(RemoteDefinitions.Events.PLACE_ITEM_RESULT, function(result)
		self:OnPlacementResult(result)
	end)

	print("[TutorialComponent] Initialized")
end

function TutorialComponent:ConnectRemote(eventName, handler)
	local connection = RemoteService:Connect(eventName, handler)
	if connection then
		table.insert(self.connections, connection)
	end
end

-- Called when initial data is synced (provides baseNumber and inventory)
function TutorialComponent:OnInitialDataSynced(data)
	-- Cache player's base
	if data.baseNumber then
		local bases = Workspace:FindFirstChild("Bases")
		if bases then
			local baseName = "Base" .. data.baseNumber
			local base = bases:FindFirstChild(baseName)
			if base then
				self.playerBase = base:FindFirstChild("PlacementZone")
			end
		end
	end

	-- Track inventory state for skip conditions
	if data.inventory then
		self.hasBotInInventory = data.inventory.bots and #data.inventory.bots > 0
		self.hasCubeInInventory = data.inventory.cubes and #data.inventory.cubes > 0
	end

	-- Track placed items state
	if data.placedItems then
		self.hasBotPlaced = data.placedItems.bots and #data.placedItems.bots > 0
		self.hasCubePlaced = data.placedItems.cubes and #data.placedItems.cubes > 0
	end
end

-- Called when server sends tutorial init
function TutorialComponent:OnTutorialInit(data)
	if not data then return end

	-- Check if we should start tutorial
	if data.skip then
		print("[TutorialComponent] Tutorial skipped (already completed or has items)")
		return
	end

	if data.step then
		print("[TutorialComponent] Starting tutorial at step:", data.step)
		self.isActive = true
		self:SetStep(data.step)
	end
end

-- Set the current tutorial step
function TutorialComponent:SetStep(step)
	-- Clean up previous step
	self:CleanupBeam()
	self:HideShopArrow()
	self:HideTutorialToast()

	self.currentStep = step

	if not step then
		self.isActive = false
		return
	end

	-- Show persistent notification
	local message = TUTORIAL_MESSAGES[step]
	if message then
		local notificationComponent = self.playerClient:GetComponent("Notification")
		if notificationComponent then
			self.tutorialToastId = notificationComponent:ShowToast(message, "info", { persistent = true })
		end
	end

	-- Setup beam to target
	local target = self:GetTargetForStep(step)
	if target then
		self:SetupBeam(target)
	end

	-- Setup arrow for shop steps
	if step == 1 then
		self:ShowShopArrow("Bots")
	elseif step == 2 then
		self:ShowShopArrow("Cubes")
	end

	print("[TutorialComponent] Set step to:", step)
end

-- Get the beam target part for a step
function TutorialComponent:GetTargetForStep(step)
	if step == 1 then
		return self.botsStallTarget
	elseif step == 2 then
		return self.cubesStallTarget
	elseif step == 3 then
		return self.playerBase
	end
	return nil
end

-- Setup beam from player to target
function TutorialComponent:SetupBeam(targetPart)
	if not targetPart then
		warn("[TutorialComponent] No target part for beam")
		return
	end

	-- Wait for character
	local character = self.player.Character
	if not character then
		character = self.player.CharacterAdded:Wait()
	end

	local rootPart = character:WaitForChild("HumanoidRootPart", 5)
	if not rootPart then
		warn("[TutorialComponent] No HumanoidRootPart for beam")
		return
	end

	-- Create attachment on player (we'll update position manually)
	self.beamAttachment0 = Instance.new("Attachment")
	self.beamAttachment0.Name = "TutorialBeamAttachment0"
	self.beamAttachment0.Parent = Workspace.Terrain

	-- Create attachment on target
	self.beamAttachment1 = Instance.new("Attachment")
	self.beamAttachment1.Name = "TutorialBeamAttachment1"
	self.beamAttachment1.WorldPosition = targetPart.Position
	self.beamAttachment1.Parent = Workspace.Terrain

	-- Create beam
	self.beam = Instance.new("Beam")
	self.beam.Name = "TutorialBeam"
	self.beam.Attachment0 = self.beamAttachment0
	self.beam.Attachment1 = self.beamAttachment1
	self.beam.Color = ColorSequence.new(BEAM_COLOR)
	self.beam.Transparency = NumberSequence.new(BEAM_TRANSPARENCY)
	self.beam.Width0 = BEAM_WIDTH
	self.beam.Width1 = BEAM_WIDTH
	self.beam.FaceCamera = true
	self.beam.Texture = BEAM_TEXTURE
	self.beam.TextureMode = BEAM_TEXTURE_MODE
	self.beam.TextureLength = BEAM_TEXTURE_LENGTH
	self.beam.TextureSpeed = BEAM_TEXTURE_SPEED
	self.beam.LightEmission = BEAM_LIGHT_EMISSION
	self.beam.Parent = Workspace

	-- Update beam position on RenderStepped
	self.beamUpdateConnection = RunService.RenderStepped:Connect(function()
		self:UpdateBeamPosition()
	end)
end

-- Update beam attachment0 to follow player
function TutorialComponent:UpdateBeamPosition()
	if not self.beam or not self.beamAttachment0 then return end

	local character = self.player.Character
	if not character then return end

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart then
		self.beamAttachment0.WorldPosition = rootPart.Position
	end
end

-- Cleanup beam
function TutorialComponent:CleanupBeam()
	if self.beamUpdateConnection then
		self.beamUpdateConnection:Disconnect()
		self.beamUpdateConnection = nil
	end

	if self.beam then
		self.beam:Destroy()
		self.beam = nil
	end

	if self.beamAttachment0 then
		self.beamAttachment0:Destroy()
		self.beamAttachment0 = nil
	end

	if self.beamAttachment1 then
		self.beamAttachment1:Destroy()
		self.beamAttachment1 = nil
	end
end

-- Show arrow on shop buy button
function TutorialComponent:ShowShopArrow(shopType)
	local shopComponent = self.playerClient:GetComponent("Shop")
	if not shopComponent then return end

	-- Get the first item ID based on shop type
	local itemType = shopType == "Bots" and "bot" or "cube"
	local dataModule = itemType == "bot" and BotData or CubeData
	local sortedItems = dataModule.GetAllSorted()

	if #sortedItems == 0 then return end

	local firstItemId = sortedItems[1].id
	local itemFrames = shopComponent.shopItemFrames[itemType]
	if not itemFrames then return end

	local itemFrame = itemFrames[firstItemId]
	if not itemFrame then return end

	-- Get the MoneyBuyButton
	local buyButton = itemFrame:FindFirstChild("MoneyBuyButton")
	if not buyButton then return end

	-- Clone and parent the arrow
	local arrowTemplate = ReplicatedStorage:WaitForChild("UI"):FindFirstChild("ItemArrow")
	if not arrowTemplate then
		warn("[TutorialComponent] ItemArrow template not found")
		return
	end

	self.itemArrow = arrowTemplate:Clone()
	self.itemArrow.Visible = true
	self.itemArrow.Parent = buyButton

	-- Start bob animation
	local startPos = self.itemArrow.Position
	local endPos = UDim2.new(-0.35, 0, 0, 0)  -- Move right toward button

	self.arrowTween = TweenService:Create(self.itemArrow, ARROW_BOB_INFO, {
		Position = endPos
	})
	self.arrowTween:Play()

	print("[TutorialComponent] Showing arrow on", shopType, "shop")
end

-- Hide shop arrow
function TutorialComponent:HideShopArrow()
	if self.arrowTween then
		self.arrowTween:Cancel()
		self.arrowTween = nil
	end

	if self.itemArrow then
		self.itemArrow:Destroy()
		self.itemArrow = nil
	end
end

-- Hide tutorial toast
function TutorialComponent:HideTutorialToast()
	if self.tutorialToastId then
		local notificationComponent = self.playerClient:GetComponent("Notification")
		if notificationComponent then
			notificationComponent:HideToast(self.tutorialToastId, true)
		end
		self.tutorialToastId = nil
	end
end

-- Handle purchase result
-- Handle purchase result
function TutorialComponent:OnPurchaseResult(result)
	if not self.isActive or not result.success then return end

	local itemType = result.itemType

	-- Step 1: Bot purchased -> advance to step 2
	if self.currentStep == 1 and itemType == "bot" then
		self.hasBotInInventory = true
		self:SetStep(2)
		return
	end

	-- Step 2: Cube purchased -> advance to step 3
	if self.currentStep == 2 and itemType == "cube" then
		self.hasCubeInInventory = true
		self:SetStep(3)
		return
	end
end

-- Handle placement result
function TutorialComponent:OnPlacementResult(result)
	if not self.isActive or not result.success then return end

	local itemType = result.itemType

	-- Track what's been placed
	if itemType == "bot" then
		self.hasBotPlaced = true
	elseif itemType == "cube" then
		self.hasCubePlaced = true
	end

	-- Step 3: Check if both bot and cube are placed
	if self.currentStep == 3 then
		if self.hasBotPlaced and self.hasCubePlaced then
			self:CompleteTutorial()
		end
	end
end

-- Complete the tutorial
function TutorialComponent:CompleteTutorial()
	print("[TutorialComponent] Tutorial completed!")

	-- Clean up
	self:CleanupBeam()
	self:HideShopArrow()
	self:HideTutorialToast()
	self.currentStep = nil
	self.isActive = false

	-- Notify server to save completion
	RemoteService:FireServer(RemoteDefinitions.Events.TUTORIAL_COMPLETE)

	-- Show completion notification
	local notificationComponent = self.playerClient:GetComponent("Notification")
	if notificationComponent then
		notificationComponent:ShowToast("Tutorial complete! You're ready to farm data!", "success", { duration = 3 })
	end
end

-- Handle character respawn (re-setup beam if active)
function TutorialComponent:OnCharacterAdded(character)
	if self.isActive and self.currentStep then
		-- Re-setup beam after respawn
		task.wait(0.5)  -- Small delay to ensure character is ready
		self:CleanupBeam()
		local target = self:GetTargetForStep(self.currentStep)
		if target then
			self:SetupBeam(target)
		end
	end
end

function TutorialComponent:Cleanup()
	-- Clean up beam
	self:CleanupBeam()

	-- Clean up arrow
	self:HideShopArrow()

	-- Clean up persistent notification
	self:HideTutorialToast()

	-- Disconnect all connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	self.isActive = false
	self.currentStep = nil

	print("[TutorialComponent] Cleaned up")
end

return TutorialComponent
