-- ReplicatedStorage/Modules/LocalComponents/CollectionEffectsComponent.lua
-- Handles visual effects when collecting data from cubes
-- 1. Electric burst particle effect at the cube
-- 2. Coin particles bursting from the cube
-- 3. UI coins flying from player to money icon

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

-- Configuration
local COIN_IMAGE_ID = "rbxassetid://123630078285244"
local ELECTRIC_COLOR = Color3.fromRGB(134, 199, 255) -- Light blue electric color
local EFFECT_CLEANUP_TIME = 2 -- Seconds before cleaning up effect parts
-- Cube size range
local MIN_CUBE_SIZE = 1
local MAX_CUBE_SIZE = 13

-- Base values (for the smallest 1x1x1 cube)
local BASE_COIN_SIZE = 0.5
local BASE_COIN_SPEED = 15
local BASE_COIN_COUNT = 6
local BASE_ELECTRIC_SIZE = 1
local BASE_ELECTRIC_SPEED = 4
local BASE_ELECTRIC_COUNT = 10

-- Max values (for the largest ~13x13x13 cube)
local MAX_COIN_SIZE = 1.5
local MAX_COIN_SPEED = 40
local MAX_COIN_COUNT = 12
local MAX_ELECTRIC_SIZE = 3
local MAX_ELECTRIC_SPEED = 12
local MAX_ELECTRIC_COUNT = 20

-- UI Coin animation config (scale-based for resolution independence)
local BASE_UI_COIN_COUNT = 5
local MAX_UI_COIN_COUNT = 10
local UI_COIN_SIZE_SCALE = 0.048 -- Size as fraction of viewport height
local UI_COIN_DURATION = 1.0 -- seconds for each coin to travel
local UI_COIN_SPAWN_DELAY = 0.05 -- seconds between each coin spawn
local UI_COIN_SPREAD_SCALE = 0.08 -- spread as fraction of viewport size
local UI_COIN_ARC_HEIGHT_SCALE = 0.15 -- arc height as fraction of viewport height
local UI_COIN_ARC_VARIANCE_SCALE = 0.1 -- horizontal arc variance as fraction of viewport width

local CollectionEffectsComponent = {}
CollectionEffectsComponent.__index = CollectionEffectsComponent

function CollectionEffectsComponent.new(playerClient)
	local self = setmetatable({}, CollectionEffectsComponent)

	self.playerClient = playerClient
	self.player = playerClient.player
	self.connections = {}
	self.destroyed = false -- Flag to prevent spawning after cleanup

	self:Initialize()
	return self
end

function CollectionEffectsComponent:Initialize()
	-- Cache UI references for coin animation
	local playerGui = self.player:WaitForChild("PlayerGui")
	self.mainGUI = playerGui:WaitForChild("MainGUI")
	local lowerLeftFrame = self.mainGUI:WaitForChild("LowerLeftFrame")
	local moneyFrame = lowerLeftFrame:WaitForChild("MoneyFrame")
	self.coinIcon = moneyFrame:WaitForChild("ImageLabel") -- Target the coin icon specifically
	
	-- Listen for cube collection events
	local collectConn = RemoteService:Connect(RemoteDefinitions.Events.CUBE_COLLECTED, function(data)
		self:OnCubeCollected(data)
	end)
	table.insert(self.connections, collectConn)

	print("[CollectionEffectsComponent] Initialized")
end

-- Called when player collects data from a cube
function CollectionEffectsComponent:OnCubeCollected(data)
	local amount = data.amount
	local cubePosition = data.cubePosition
	local cubeSize = data.cubeSize

	if not amount or amount <= 0 then return end

	-- Use position/size from server if available (fast path)
	if cubePosition and cubeSize then
		-- Calculate normalized scale (0 to 1) based on cube size
		local maxDimension = math.max(cubeSize.X, cubeSize.Y, cubeSize.Z)
		local normalizedScale = math.clamp((maxDimension - MIN_CUBE_SIZE) / (MAX_CUBE_SIZE - MIN_CUBE_SIZE), 0, 1)

		-- Play effects using server-provided data
		self:PlayElectricBurst(cubePosition, cubeSize, normalizedScale)
		self:PlayCoinUIAnimation(normalizedScale)
		return
	end

	-- Fallback: find cube instance (for bulk collection or legacy)
	local cubeUUID = data.cubeUUID
	if not cubeUUID or cubeUUID == "all" then
		-- Bulk collection - just play coin animation with default scale
		self:PlayCoinUIAnimation(0.5)
		return
	end

	local cubeInstance = self:FindCubeByUUID(cubeUUID)
	if not cubeInstance then
		warn("[CollectionEffectsComponent] Could not find cube with UUID:", cubeUUID)
		return
	end

	-- Get the cube's main part for positioning effects
	local cubePart = cubeInstance:IsA("Model") 
		and (cubeInstance.PrimaryPart or cubeInstance:FindFirstChildWhichIsA("BasePart")) 
		or cubeInstance

	if not cubePart then return end

	-- Calculate normalized scale (0 to 1) based on cube size
	local cubeSizeFallback = cubePart.Size
	local maxDimension = math.max(cubeSizeFallback.X, cubeSizeFallback.Y, cubeSizeFallback.Z)
	local normalizedScale = math.clamp((maxDimension - MIN_CUBE_SIZE) / (MAX_CUBE_SIZE - MIN_CUBE_SIZE), 0, 1)

	-- Play effects
	self:PlayElectricBurst(cubePart.Position, cubeSizeFallback, normalizedScale)
	self:PlayCoinUIAnimation(normalizedScale)
end

-- Find cube instance by UUID in the player's base
function CollectionEffectsComponent:FindCubeByUUID(uuid)
	local baseNumber = self.playerClient:GetBaseNumber()
	if not baseNumber then return nil end

	local basesFolder = Workspace:FindFirstChild("Bases")
	if not basesFolder then return nil end

	local baseModel = basesFolder:FindFirstChild("Base" .. baseNumber)
	if not baseModel then return nil end

	local placedItems = baseModel:FindFirstChild("PlacedItems")
	if not placedItems then return nil end

	for _, item in ipairs(placedItems:GetChildren()) do
		if item:GetAttribute("UUID") == uuid then
			return item
		end
	end

	return nil
end

-- Create and play electric burst effect at the cube position
-- cubePosition: Vector3 world position of cube center
-- cubeSize: Vector3 size of the cube
function CollectionEffectsComponent:PlayElectricBurst(cubePosition, cubeSize, normalizedScale)
	-- Create a temporary invisible part at the top of the cube for particle emission
	-- This allows us to use Shape = Box to emit across the cube's top surface
	local emitterPart = Instance.new("Part")
	emitterPart.Name = "ElectricBurstEmitter"
	emitterPart.Anchored = true
	emitterPart.CanCollide = false
	emitterPart.CanQuery = false
	emitterPart.CanTouch = false
	emitterPart.Transparency = 1
	-- Size matches cube's X/Z but thin on Y (emission surface)
	emitterPart.Size = Vector3.new(cubeSize.X, 0.1, cubeSize.Z)
	-- Position at top of cube
	emitterPart.Position = cubePosition + Vector3.new(0, cubeSize.Y / 2, 0)
	emitterPart.Parent = Workspace

	-- Lerp values between base and max based on normalized scale (0-1)
	local function lerp(min, max, t)
		return min + (max - min) * t
	end
	
	local particleSize = lerp(BASE_ELECTRIC_SIZE, MAX_ELECTRIC_SIZE, normalizedScale)
	local particleSpeed = lerp(BASE_ELECTRIC_SPEED, MAX_ELECTRIC_SPEED, normalizedScale)
	local emitCount = math.floor(lerp(BASE_ELECTRIC_COUNT, MAX_ELECTRIC_COUNT, normalizedScale))

	-- Create the electric burst particle emitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "ElectricBurst"
	
	-- Emission shape - spread across the cube's top surface
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	emitter.ShapePartial = 1 -- Use full size of emitterPart
	
	-- Visual properties (scaled)
	emitter.Color = ColorSequence.new(ELECTRIC_COLOR)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, particleSize),
		NumberSequenceKeypoint.new(0.25, particleSize * 0.5),
		NumberSequenceKeypoint.new(1, particleSize),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Rotation = NumberRange.new(-360, 360)
	emitter.Brightness = 3
	
	-- Burst behavior - emit upward from top surface
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.SpreadAngle = Vector2.new(120, 120) -- Upward cone
	emitter.Lifetime = NumberRange.new(0.3, 0.5)
	emitter.Speed = NumberRange.new(particleSpeed * 0.5, particleSpeed * 1.5)
	emitter.Rate = 0 -- We'll use :Emit() for burst
	emitter.Drag = 3
	
	-- Glow effect
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	
	emitter.Parent = emitterPart
	
	-- Emit burst
	emitter.Enabled = false
	emitter:Emit(emitCount)
	
	-- Cleanup after particles fade
	Debris:AddItem(emitterPart, EFFECT_CLEANUP_TIME)
end

-- Create and play coin burst effect at the cube
function CollectionEffectsComponent:PlayCoinBurst(cubePart, normalizedScale, amount)
	-- Get camera to determine direction toward screen/UI
	local camera = Workspace.CurrentCamera
	if not camera then return end
	
	-- Calculate cube world position (top of cube)
	local cubeTopPosition = cubePart.Position + Vector3.new(0, cubePart.Size.Y / 2, 0)
	
	-- Calculate direction from cube toward camera (where the money UI is on screen)
	local directionToCamera = (camera.CFrame.Position - cubeTopPosition).Unit
	
	-- Create an attachment oriented to face the camera
	local attachment = Instance.new("Attachment")
	attachment.Name = "CoinBurstAttachment"
	-- Set CFrame so the attachment's "Front" faces toward the camera
	attachment.CFrame = CFrame.new(Vector3.new(0, cubePart.Size.Y / 2, 0), Vector3.new(0, cubePart.Size.Y / 2, 0) + directionToCamera)
	attachment.Parent = cubePart

	-- Lerp values between base and max based on normalized scale (0-1)
	local function lerp(min, max, t)
		return min + (max - min) * t
	end
	
	local particleSize = lerp(BASE_COIN_SIZE, MAX_COIN_SIZE, normalizedScale)
	local particleSpeed = lerp(BASE_COIN_SPEED, MAX_COIN_SPEED, normalizedScale)
	local emitCount = math.floor(lerp(BASE_COIN_COUNT, MAX_COIN_COUNT, normalizedScale))

	-- Create the coin particle emitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "CoinBurst"
	
	-- Use the coin image as texture
	emitter.Texture = COIN_IMAGE_ID
	
	-- Visual properties (scaled)
	emitter.Color = ColorSequence.new(Color3.new(1, 1, 1)) -- Keep original coin color
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, particleSize * 0.5),
		NumberSequenceKeypoint.new(0.3, particleSize),
		NumberSequenceKeypoint.new(1, particleSize * 0.3),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	
	-- Coin behavior - shoot toward camera/screen with slight spread
	emitter.EmissionDirection = Enum.NormalId.Front -- Toward camera
	emitter.SpreadAngle = Vector2.new(30, 30) -- Tighter cone toward UI
	emitter.Lifetime = NumberRange.new(0.6, 0.9)
	emitter.Speed = NumberRange.new(particleSpeed * 0.8, particleSpeed * 1.2)
	emitter.Rate = 0 -- We'll use :Emit() for burst
	emitter.Drag = 3
	emitter.Acceleration = Vector3.new(0, 5, 0) -- Slight upward drift as they fly toward camera
	
	-- Rotation for visual interest
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-180, 180)
	
	-- Keep coins visible and pop
	emitter.LightEmission = 0.5
	emitter.LightInfluence = 0.3
	
	emitter.Parent = attachment
	
	-- Emit burst
	emitter.Enabled = false
	emitter:Emit(emitCount)
	
	-- Cleanup after particles fade
	Debris:AddItem(attachment, EFFECT_CLEANUP_TIME)
end

-- Create and play UI coin animation from player to coin icon
function CollectionEffectsComponent:PlayCoinUIAnimation(normalizedScale)
	-- Get player's character position
	local character = self.player.Character
	if not character then return end
	
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not rootPart then return end
	
	local camera = Workspace.CurrentCamera
	if not camera then return end
	
	-- Get viewport size for scale-based calculations
	local viewportSize = camera.ViewportSize
	
	-- Convert player world position to screen position
	local playerScreenPos, onScreen = camera:WorldToScreenPoint(rootPart.Position)
	if not onScreen then return end
	
	-- Get destination (coin icon center)
	local destX = self.coinIcon.AbsolutePosition.X + self.coinIcon.AbsoluteSize.X / 2
	local destY = self.coinIcon.AbsolutePosition.Y + self.coinIcon.AbsoluteSize.Y / 2
	
	-- Calculate coin count based on cube size
	local coinCount = math.floor(BASE_UI_COIN_COUNT + (MAX_UI_COIN_COUNT - BASE_UI_COIN_COUNT) * normalizedScale)
	
	-- Spawn coins with staggered timing
	for i = 1, coinCount do
		task.delay((i - 1) * UI_COIN_SPAWN_DELAY, function()
			self:SpawnAndAnimateCoin(playerScreenPos.X, playerScreenPos.Y, destX, destY, viewportSize)
		end)
	end
end

-- Spawn a single coin and animate it using TweenService (two-part arc)
function CollectionEffectsComponent:SpawnAndAnimateCoin(startX, startY, endX, endY, viewportSize)
	-- Don't spawn if component has been cleaned up
	if self.destroyed then return end
	
	-- Calculate scale-based values from viewport
	local coinSize = viewportSize.Y * UI_COIN_SIZE_SCALE
	local spread = viewportSize.Y * UI_COIN_SPREAD_SCALE
	local arcHeight = viewportSize.Y * UI_COIN_ARC_HEIGHT_SCALE
	local arcVariance = viewportSize.X * UI_COIN_ARC_VARIANCE_SCALE
	
	-- Add random spread to start position (larger variance)
	local spreadX = (math.random() - 0.5) * 2 * spread
	local spreadY = (math.random() - 0.5) * 2 * spread
	startX = startX + spreadX
	startY = startY + spreadY
	
	-- Create coin ImageLabel
	local coin = Instance.new("ImageLabel")
	coin.Name = "CollectionCoin"
	coin.Image = COIN_IMAGE_ID
	coin.BackgroundTransparency = 1
	coin.Size = UDim2.fromOffset(coinSize, coinSize)
	coin.AnchorPoint = Vector2.new(0.5, 0.5)
	coin.Position = UDim2.fromOffset(startX, startY)
	coin.ZIndex = 100 -- Render on top
	coin.Parent = self.mainGUI
	
	-- Calculate arc midpoint (apex of the curve)
	local midX = (startX + endX) / 2 + (math.random() - 0.5) * 2 * arcVariance
	local midY = math.min(startY, endY) - arcHeight - math.random() * arcHeight * 0.5
	
	-- Duration with variance
	local totalDuration = UI_COIN_DURATION + (math.random() - 0.5) * 0.3
	local halfDuration = totalDuration / 2
	
	-- TweenInfo for first half (start to apex) - Quad Out for deceleration at top
	local tweenInfo1 = TweenInfo.new(
		halfDuration,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)
	
	-- TweenInfo for second half (apex to end) - Quad In for acceleration downward
	local tweenInfo2 = TweenInfo.new(
		halfDuration,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.In
	)
	
	-- TweenInfo for size shrink (runs full duration)
	local tweenInfoSize = TweenInfo.new(
		totalDuration,
		Enum.EasingStyle.Linear
	)
	
	-- TweenInfo for fade out (last 30% of animation)
	local tweenInfoFade = TweenInfo.new(
		totalDuration * 0.3,
		Enum.EasingStyle.Linear
	)
	
	-- First tween: move to arc apex
	local tween1 = TweenService:Create(coin, tweenInfo1, {
		Position = UDim2.fromOffset(midX, midY)
	})
	
	-- Second tween: move from apex to destination
	local tween2 = TweenService:Create(coin, tweenInfo2, {
		Position = UDim2.fromOffset(endX, endY)
	})
	
	-- Size tween: shrink to 50% over full duration
	local tweenSize = TweenService:Create(coin, tweenInfoSize, {
		Size = UDim2.fromOffset(coinSize * 0.5, coinSize * 0.5)
	})
	
	-- Chain the position tweens
	tween1.Completed:Connect(function()
		if not self.destroyed then
			tween2:Play()
		end
	end)
	
	-- Schedule fade out for last 30% of animation
	task.delay(totalDuration * 0.7, function()
		if coin.Parent and not self.destroyed then
			local tweenFade = TweenService:Create(coin, tweenInfoFade, {
				ImageTransparency = 1
			})
			tweenFade:Play()
		end
	end)
	
	-- Cleanup when second tween completes
	tween2.Completed:Connect(function()
		coin:Destroy()
	end)
	
	-- Start the animations
	tween1:Play()
	tweenSize:Play()
end

function CollectionEffectsComponent:Cleanup()
	-- Mark as destroyed to prevent new coin spawns from delayed tasks
	self.destroyed = true
	
	-- Disconnect all event connections
	for _, conn in ipairs(self.connections) do
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
	self.connections = {}

	print("[CollectionEffectsComponent] Cleaned up")
end

return CollectionEffectsComponent
