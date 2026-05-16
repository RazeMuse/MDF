-- ServerScriptService/Modules/BotAnimator.lua
-- Centralized animation manager for all placed bots
-- Runs server-side so animations replicate to all clients

local TweenService = game:GetService("TweenService")

local BotAnimator = {}
BotAnimator.__index = BotAnimator

-- Active bot tracking: {botInstance = {tweens = {}, state = "idle", config = {}, basePosition = Vector3, baseOrientation = Vector3}}
local activeBots = {}

-- Animation configurations per bot (from animation-specs.md)
-- All bots use TweenService on Position, Orientation, Size
local AnimationConfigs = {
	-- ==================== STANDARD BOTS (1-9) ====================
	
	Pixel = {
		floatHeight = 0, -- grounded
		idle = {
			type = "waddle",
			tiltAngle = 5,      -- Z rotation ±5°
			tiltSpeed = 0.8,    -- seconds per cycle
			hopHeight = 0.1,    -- studs
			hopSpeed = 1.5,     -- seconds per cycle
		},
		working = {
			speedMultiplier = 1.5,
			addHop = true,
		},
		light = { color = Color3.fromRGB(255, 255, 255), brightness = 1, range = 4 },
	},
	
	Beacon = {
		floatHeight = 0.5,
		idle = {
			type = "hover_sway",
			bobAmount = 0.15,   -- studs
			bobSpeed = 1.2,     -- seconds
			rockAngle = 3,      -- Z rotation ±3°
			rockSpeed = 2.0,
		},
		working = {
			speedMultiplier = 1.5,
			lightPulse = true,
		},
		light = { color = Color3.fromRGB(0, 255, 255), brightness = 1.2, range = 5 },
	},
	
	Buzzbyte = {
		floatHeight = 1.0,
		idle = {
			type = "figure8",
			radius = 0.2,       -- studs
			speed = 2.0,        -- seconds per loop
			yOscillation = 0.1, -- additional Y bob
		},
		working = {
			speedMultiplier = 1.8,
			addWobble = true,
		},
		light = { color = Color3.fromRGB(255, 200, 50), brightness = 1, range = 5 },
	},
	
	Retro = {
		floatHeight = 0, -- grounded CRT
		idle = {
			type = "rock",
			rockAngle = 4,      -- X rotation ±4°
			rockSpeed = 1.5,
		},
		working = {
			speedMultiplier = 2,
			lightFlicker = true,
		},
		light = { color = Color3.fromRGB(0, 255, 100), brightness = 1, range = 4 },
	},
	
	Chip = {
		floatHeight = 0, -- grounded processor
		idle = {
			type = "vibrate",
			jitterAmount = 0.02, -- studs
			jitterSpeed = 0.05,  -- very fast
		},
		working = {
			jitterMultiplier = 2,
		},
		light = { color = Color3.fromRGB(0, 255, 255), brightness = 1, range = 5 },
	},
	
	Clicker = {
		floatHeight = 0,
		idle = {
			type = "click",
			clickAngle = 15,     -- X rotation forward tilt
			clickDuration = 0.2, -- snap duration
			clickInterval = 2.5, -- seconds between clicks
		},
		working = {
			intervalMultiplier = 0.4, -- clicks more often
			addHop = true,
		},
		light = { color = Color3.fromRGB(100, 150, 255), brightness = 1, range = 5 },
	},
	
	Sprout = {
		floatHeight = 0, -- rooted plant
		idle = {
			type = "sway",
			yawAngle = 10,      -- Y rotation ±10°
			rollAngle = 3,      -- Z rotation ±3°
			swaySpeed = 2.0,
		},
		working = {
			speedMultiplier = 1.2,
		},
		light = { color = Color3.fromRGB(100, 255, 100), brightness = 0.8, range = 5 },
	},
	
	Bloom = {
		floatHeight = 0, -- flower on stem
		idle = {
			type = "flower",
			rotationSpeed = 10,  -- seconds for full 360°
			swayAngle = 5,       -- X/Z sway ±5°
			swaySpeed = 3,
		},
		working = {
			rotationMultiplier = 2,
			scalePulse = true,
			pulseAmount = 1.05,
		},
		light = { color = Color3.fromRGB(200, 255, 100), brightness = 1, range = 5 },
	},
	
	Hopper = {
		floatHeight = 0.8,
		idle = {
			type = "jitter",
			bobAmount = 0.1,
			bobSpeed = 0.5,      -- fast
			randomOffset = 0.05, -- random position variance
		},
		working = {
			speedMultiplier = 1.5,
			offsetMultiplier = 1.5,
		},
		light = { color = Color3.fromRGB(255, 180, 100), brightness = 1.2, range = 6 },
	},
	
	-- ==================== SPECIAL BOTS (10-18) ====================
	
	Glitch = {
		floatHeight = 0,
		idle = {
			type = "glitch",
			teleportDistance = 0.1,  -- studs
			teleportInterval = 0.7,  -- seconds
			rotationSnap = true,
		},
		working = {
			intervalMultiplier = 0.5,
		},
		light = { color = Color3.fromRGB(0, 255, 100), brightness = 1.5, range = 6, flicker = true },
	},
	
	Arcade = {
		floatHeight = 0.3,
		idle = {
			type = "joystick",
			tiltAngle = 8,       -- X/Z tilt ±8°
			holdDuration = 0.5,  -- hold each direction
			transitionSpeed = 0.2,
		},
		working = {
			speedMultiplier = 2,
			addBounce = true,
		},
		light = { color = Color3.fromRGB(180, 100, 255), brightness = 1.2, range = 6 },
	},
	
	Pulse = {
		floatHeight = 0,
		idle = {
			type = "heartbeat",
			scaleMin = 1.0,
			scaleMax = 1.03,
			beatSpeed = 1.0,     -- seconds per beat
		},
		working = {
			beatSpeedMultiplier = 1.67, -- faster heartbeat (0.6s)
		},
		light = { color = Color3.fromRGB(100, 150, 255), brightness = 1.5, range = 6, pulse = true },
	},
	
	Firewall = {
		floatHeight = 0,
		idle = {
			type = "shuffle",
			shuffleDistance = 0.3, -- studs side-to-side
			shuffleSpeed = 2.0,
			forwardLean = 3,       -- slight X rotation
		},
		working = {
			speedMultiplier = 1.5,
		},
		light = { color = Color3.fromRGB(0, 255, 255), brightness = 1.5, range = 7 },
	},
	
	Binary = {
		floatHeight = 0.2,
		idle = {
			type = "dual_rotate",
			rotationSpeed = 8,   -- seconds for full cycle
			bobAmount = 0.1,
		},
		working = {
			rotationMultiplier = 2,
		},
		light = { color = Color3.fromRGB(255, 255, 255), brightness = 1.5, range = 7, colorShift = Color3.fromRGB(255, 100, 100) },
	},
	
	Cache = {
		floatHeight = 0.8,
		idle = {
			type = "orbit",
			xRotationSpeed = 6,  -- seconds per X rotation
			yRotationSpeed = 8,  -- seconds per Y rotation
		},
		working = {
			speedMultiplier = 2,
		},
		light = { color = Color3.fromRGB(180, 100, 255), brightness = 1.8, range = 8 },
	},
	
	Blaze = {
		floatHeight = 0.6,
		idle = {
			type = "jet",
			forwardTilt = 5,     -- X rotation
			bobAmount = 0.1,
			bobSpeed = 0.8,      -- aggressive
		},
		working = {
			tiltIncrease = 5,    -- more forward lean
			speedMultiplier = 1.3,
		},
		light = { color = Color3.fromRGB(255, 100, 50), brightness = 2, range = 8 },
	},
	
	Syntax = {
		floatHeight = 0,
		idle = {
			type = "typing",
			bobAmount = 0.05,
			-- Rhythmic pattern: quick bobs in groups
			bobPattern = {0.15, 0.15, 0.15, 0.4}, -- timing pattern
		},
		working = {
			speedMultiplier = 1.5,
		},
		light = { color = Color3.fromRGB(200, 100, 255), brightness = 1.5, range = 7 },
	},
	
	Orbit = {
		floatHeight = 0.5,
		idle = {
			type = "planetary",
			rotationSpeed = 20,  -- very slow, 20s per rotation
			driftAmount = 0.1,  -- gentle multi-axis drift
			driftSpeed = 8,
		},
		working = {
			scalePulse = true,
			pulseAmount = 1.02,
		},
		light = { color = Color3.fromRGB(50, 100, 255), brightness = 2, range = 10 },
	},
}

-- ==================== HELPER FUNCTIONS ====================

local function cancelTweens(botData)
	if not botData or not botData.tweens then return end
	for _, tween in ipairs(botData.tweens) do
		if tween then
			tween:Cancel()
		end
	end
	botData.tweens = {}
end

local function getBasePart(botInstance)
	if botInstance:IsA("Model") then
		return botInstance.PrimaryPart or botInstance:FindFirstChildWhichIsA("BasePart")
	elseif botInstance:IsA("BasePart") then
		return botInstance
	end
	return nil
end

-- ==================== ANIMATION IMPLEMENTATIONS ====================

-- Generic bob animation (up and down)
local function createBobTween(part, baseY, amount, duration, botData)
	local tweenInfo = TweenInfo.new(duration / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local targetPos = part.Position + Vector3.new(0, amount, 0)
	local tween = TweenService:Create(part, tweenInfo, { Position = targetPos })
	table.insert(botData.tweens, tween)
	return tween
end

-- Generic rotation tween (oscillating)
local function createRotationTween(part, axis, angle, duration, botData)
	local tweenInfo = TweenInfo.new(duration / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local baseOrientation = part.Orientation
	local targetOrientation
	
	if axis == "X" then
		targetOrientation = baseOrientation + Vector3.new(angle, 0, 0)
	elseif axis == "Y" then
		targetOrientation = baseOrientation + Vector3.new(0, angle, 0)
	elseif axis == "Z" then
		targetOrientation = baseOrientation + Vector3.new(0, 0, angle)
	end
	
	local tween = TweenService:Create(part, tweenInfo, { Orientation = targetOrientation })
	table.insert(botData.tweens, tween)
	return tween
end

-- ==================== ANIMATION TYPE HANDLERS ====================

local function playWaddleAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.tiltSpeed / config.working.speedMultiplier or config.tiltSpeed
	local hopSpeed = isWorking and config.hopSpeed / config.working.speedMultiplier or config.hopSpeed
	
	-- Z tilt (waddle)
	local tiltTween = createRotationTween(part, "Z", config.tiltAngle, speed, botData)
	tiltTween:Play()
	
	-- Y hop
	local hopTween = createBobTween(part, botData.basePosition.Y, config.hopHeight, hopSpeed, botData)
	hopTween:Play()
end

local function playHoverSwayAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.bobSpeed / config.working.speedMultiplier or config.bobSpeed
	local rockSpeed = isWorking and config.rockSpeed / config.working.speedMultiplier or config.rockSpeed
	
	-- Y bob
	local bobTween = createBobTween(part, botData.basePosition.Y, config.bobAmount, speed, botData)
	bobTween:Play()
	
	-- Z rock
	local rockTween = createRotationTween(part, "Z", config.rockAngle, rockSpeed, botData)
	rockTween:Play()
end

local function playFigure8Animation(part, config, botData, isWorking)
	local speed = isWorking and config.speed / config.working.speedMultiplier or config.speed
	local radius = config.radius
	
	-- Figure-8 is complex - we'll simulate with offset X and Z oscillations at different rates
	local tweenInfoX = TweenInfo.new(speed / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local tweenInfoZ = TweenInfo.new(speed, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	
	-- We need to use a loop for true figure-8, so we'll approximate with combined bobs
	local yBob = createBobTween(part, botData.basePosition.Y, config.yOscillation, speed / 2, botData)
	yBob:Play()
	
	-- X oscillation
	local basePos = botData.basePosition
	local xTween = TweenService:Create(part, tweenInfoX, { 
		Position = basePos + Vector3.new(radius, 0, 0) 
	})
	table.insert(botData.tweens, xTween)
	xTween:Play()
end

local function playRockAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.rockSpeed / config.working.speedMultiplier or config.rockSpeed
	
	local rockTween = createRotationTween(part, "X", config.rockAngle, speed, botData)
	rockTween:Play()
end

local function playVibrateAnimation(part, config, botData, isWorking)
	local jitter = isWorking and config.jitterAmount * (config.working.jitterMultiplier or 2) or config.jitterAmount
	local speed = config.jitterSpeed
	
	-- Vibration needs a coroutine for random movement
	local thread = task.spawn(function()
		local basePos = botData.basePosition
		while botData.active do
			local offset = Vector3.new(
				(math.random() - 0.5) * 2 * jitter,
				(math.random() - 0.5) * 2 * jitter,
				(math.random() - 0.5) * 2 * jitter
			)
			local tweenInfo = TweenInfo.new(speed, Enum.EasingStyle.Linear)
			local tween = TweenService:Create(part, tweenInfo, { Position = basePos + offset })
			tween:Play()
			task.wait(speed)
		end
	end)
	botData.thread = thread
end

local function playClickAnimation(part, config, botData, isWorking)
	local interval = isWorking and config.clickInterval * (config.working.intervalMultiplier or 0.5) or config.clickInterval
	local duration = config.clickDuration
	
	local thread = task.spawn(function()
		local baseOrientation = botData.baseOrientation
		while botData.active do
			-- Quick forward tilt
			local downTween = TweenService:Create(part, TweenInfo.new(duration / 2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Orientation = baseOrientation + Vector3.new(-config.clickAngle, 0, 0)
			})
			downTween:Play()
			downTween.Completed:Wait()
			
			-- Snap back
			local upTween = TweenService:Create(part, TweenInfo.new(duration / 2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Orientation = baseOrientation
			})
			upTween:Play()
			upTween.Completed:Wait()
			
			task.wait(interval)
		end
	end)
	botData.thread = thread
end

local function playSwayAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.swaySpeed / config.working.speedMultiplier or config.swaySpeed
	
	local yawTween = createRotationTween(part, "Y", config.yawAngle, speed, botData)
	yawTween:Play()
	
	local rollTween = createRotationTween(part, "Z", config.rollAngle, speed * 1.3, botData)
	rollTween:Play()
end

local function playFlowerAnimation(part, config, botData, isWorking)
	local rotSpeed = isWorking and config.rotationSpeed / (config.working.rotationMultiplier or 2) or config.rotationSpeed
	local swaySpeed = config.swaySpeed
	
	-- Continuous Y rotation
	local thread = task.spawn(function()
		while botData.active do
			local currentOrientation = part.Orientation
			local targetOrientation = currentOrientation + Vector3.new(0, 360, 0)
			local tween = TweenService:Create(part, TweenInfo.new(rotSpeed, Enum.EasingStyle.Linear), {
				Orientation = targetOrientation
			})
			table.insert(botData.tweens, tween)
			tween:Play()
			tween.Completed:Wait()
		end
	end)
	botData.thread = thread
	
	-- X/Z sway
	local swayTween = createRotationTween(part, "X", config.swayAngle, swaySpeed, botData)
	swayTween:Play()
end

local function playJitterAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.bobSpeed / config.working.speedMultiplier or config.bobSpeed
	local offset = isWorking and config.randomOffset * config.working.offsetMultiplier or config.randomOffset
	
	-- Fast bob
	local bobTween = createBobTween(part, botData.basePosition.Y, config.bobAmount, speed, botData)
	bobTween:Play()
	
	-- Random position offsets
	local thread = task.spawn(function()
		local basePos = botData.basePosition
		while botData.active do
			local randomOffset = Vector3.new(
				(math.random() - 0.5) * 2 * offset,
				0,
				(math.random() - 0.5) * 2 * offset
			)
			local tween = TweenService:Create(part, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
				Position = basePos + randomOffset + Vector3.new(0, config.bobAmount / 2, 0)
			})
			tween:Play()
			task.wait(0.2 + math.random() * 0.1)
		end
	end)
	botData.thread = thread
end

local function playGlitchAnimation(part, config, botData, isWorking)
	local interval = isWorking and config.teleportInterval * config.working.intervalMultiplier or config.teleportInterval
	
	local thread = task.spawn(function()
		local basePos = botData.basePosition
		local baseOrientation = botData.baseOrientation
		while botData.active do
			-- Random teleport
			local offset = Vector3.new(
				(math.random() - 0.5) * 2 * config.teleportDistance,
				(math.random() - 0.5) * 2 * config.teleportDistance,
				(math.random() - 0.5) * 2 * config.teleportDistance
			)
			part.Position = basePos + offset
			
			-- Optional rotation snap
			if config.rotationSnap and math.random() < 0.3 then
				part.Orientation = baseOrientation + Vector3.new(
					math.random(-10, 10),
					math.random(-10, 10),
					math.random(-10, 10)
				)
			end
			
			task.wait(interval + math.random() * 0.3)
			
			-- Snap back occasionally
			if math.random() < 0.5 then
				part.Position = basePos
				part.Orientation = baseOrientation
			end
		end
	end)
	botData.thread = thread
end

local function playJoystickAnimation(part, config, botData, isWorking)
	local transitionSpeed = isWorking and config.transitionSpeed / config.working.speedMultiplier or config.transitionSpeed
	local holdDuration = isWorking and config.holdDuration / config.working.speedMultiplier or config.holdDuration
	
	local thread = task.spawn(function()
		local baseOrientation = botData.baseOrientation
		local directions = {
			Vector3.new(config.tiltAngle, 0, 0),   -- forward
			Vector3.new(-config.tiltAngle, 0, 0),  -- back
			Vector3.new(0, 0, config.tiltAngle),   -- left
			Vector3.new(0, 0, -config.tiltAngle),  -- right
		}
		
		while botData.active do
			local dir = directions[math.random(1, #directions)]
			local tween = TweenService:Create(part, TweenInfo.new(transitionSpeed, Enum.EasingStyle.Quad), {
				Orientation = baseOrientation + dir
			})
			tween:Play()
			tween.Completed:Wait()
			task.wait(holdDuration)
		end
	end)
	botData.thread = thread
end

local function playHeartbeatAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.beatSpeed / config.working.beatSpeedMultiplier or config.beatSpeed
	
	local thread = task.spawn(function()
		local baseSize = botData.baseSize
		while botData.active do
			-- Expand
			local expandTween = TweenService:Create(part, TweenInfo.new(speed * 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = baseSize * config.scaleMax
			})
			expandTween:Play()
			expandTween.Completed:Wait()
			
			-- Contract
			local contractTween = TweenService:Create(part, TweenInfo.new(speed * 0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Size = baseSize * config.scaleMin
			})
			contractTween:Play()
			contractTween.Completed:Wait()
		end
	end)
	botData.thread = thread
end

local function playShuffleAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.shuffleSpeed / config.working.speedMultiplier or config.shuffleSpeed
	
	-- Side-to-side X position
	local basePos = botData.basePosition
	local tweenInfo = TweenInfo.new(speed / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local shuffleTween = TweenService:Create(part, tweenInfo, {
		Position = basePos + Vector3.new(config.shuffleDistance, 0, 0)
	})
	table.insert(botData.tweens, shuffleTween)
	shuffleTween:Play()
	
	-- Forward lean
	if config.forwardLean then
		part.Orientation = botData.baseOrientation + Vector3.new(-config.forwardLean, 0, 0)
	end
end

local function playDualRotateAnimation(part, config, botData, isWorking)
	local speed = isWorking and config.rotationSpeed / config.working.rotationMultiplier or config.rotationSpeed
	
	-- Continuous Y rotation to show both faces
	local thread = task.spawn(function()
		while botData.active do
			local currentOrientation = part.Orientation
			local tween = TweenService:Create(part, TweenInfo.new(speed, Enum.EasingStyle.Linear), {
				Orientation = currentOrientation + Vector3.new(0, 360, 0)
			})
			tween:Play()
			tween.Completed:Wait()
		end
	end)
	botData.thread = thread
	
	-- Gentle bob
	if config.bobAmount then
		local bobTween = createBobTween(part, botData.basePosition.Y, config.bobAmount, speed / 4, botData)
		bobTween:Play()
	end
end

local function playOrbitAnimation(part, config, botData, isWorking)
	local xSpeed = isWorking and config.xRotationSpeed / config.working.speedMultiplier or config.xRotationSpeed
	local ySpeed = isWorking and config.yRotationSpeed / config.working.speedMultiplier or config.yRotationSpeed
	
	-- Multi-axis rotation
	local thread = task.spawn(function()
		local startTime = tick()
		while botData.active do
			local elapsed = tick() - startTime
			local xAngle = (elapsed / xSpeed) * 360
			local yAngle = (elapsed / ySpeed) * 360
			
			part.Orientation = botData.baseOrientation + Vector3.new(xAngle % 360, yAngle % 360, 0)
			task.wait(0.03) -- ~30fps update
		end
	end)
	botData.thread = thread
end

local function playJetAnimation(part, config, botData, isWorking)
	local tilt = isWorking and config.forwardTilt + config.working.tiltIncrease or config.forwardTilt
	local speed = isWorking and config.bobSpeed / config.working.speedMultiplier or config.bobSpeed
	
	-- Set forward tilt
	part.Orientation = botData.baseOrientation + Vector3.new(-tilt, 0, 0)
	
	-- Aggressive bob
	local bobTween = createBobTween(part, botData.basePosition.Y, config.bobAmount, speed, botData)
	bobTween:Play()
end

local function playTypingAnimation(part, config, botData, isWorking)
	local pattern = config.bobPattern
	local speedMult = isWorking and config.working.speedMultiplier or 1
	
	local thread = task.spawn(function()
		local basePos = botData.basePosition
		local patternIndex = 1
		
		while botData.active do
			-- Quick bob down and up
			local downTween = TweenService:Create(part, TweenInfo.new(0.05 / speedMult, Enum.EasingStyle.Quad), {
				Position = basePos - Vector3.new(0, config.bobAmount, 0)
			})
			downTween:Play()
			downTween.Completed:Wait()
			
			local upTween = TweenService:Create(part, TweenInfo.new(0.05 / speedMult, Enum.EasingStyle.Quad), {
				Position = basePos
			})
			upTween:Play()
			upTween.Completed:Wait()
			
			-- Wait according to pattern
			task.wait(pattern[patternIndex] / speedMult)
			patternIndex = (patternIndex % #pattern) + 1
		end
	end)
	botData.thread = thread
end

local function playPlanetaryAnimation(part, config, botData, isWorking)
	local rotSpeed = config.rotationSpeed
	local driftSpeed = config.driftSpeed
	
	-- Very slow Y rotation
	local thread = task.spawn(function()
		while botData.active do
			local currentOrientation = part.Orientation
			local tween = TweenService:Create(part, TweenInfo.new(rotSpeed, Enum.EasingStyle.Linear), {
				Orientation = currentOrientation + Vector3.new(0, 360, 0)
			})
			tween:Play()
			tween.Completed:Wait()
		end
	end)
	botData.thread = thread
	
	-- Gentle drift
	local driftTween = createBobTween(part, botData.basePosition.Y, config.driftAmount, driftSpeed, botData)
	driftTween:Play()
	
	-- Scale pulse when working
	if isWorking and config.working.scalePulse then
		local pulseTween = TweenService:Create(part, 
			TweenInfo.new(2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), 
			{ Size = botData.baseSize * config.working.pulseAmount }
		)
		table.insert(botData.tweens, pulseTween)
		pulseTween:Play()
	end
end

-- ==================== ANIMATION DISPATCHER ====================

local function playAnimation(part, config, botData, isWorking)
	local idleConfig = config.idle
	local animType = idleConfig.type
	
	-- Merge idle config with working modifiers for easier access
	local mergedConfig = {}
	for k, v in pairs(idleConfig) do
		mergedConfig[k] = v
	end
	mergedConfig.working = config.working or {}
	
	if animType == "waddle" then
		playWaddleAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "hover_sway" then
		playHoverSwayAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "figure8" then
		playFigure8Animation(part, mergedConfig, botData, isWorking)
	elseif animType == "rock" then
		playRockAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "vibrate" then
		playVibrateAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "click" then
		playClickAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "sway" then
		playSwayAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "flower" then
		playFlowerAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "jitter" then
		playJitterAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "glitch" then
		playGlitchAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "joystick" then
		playJoystickAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "heartbeat" then
		playHeartbeatAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "shuffle" then
		playShuffleAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "dual_rotate" then
		playDualRotateAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "orbit" then
		playOrbitAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "jet" then
		playJetAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "typing" then
		playTypingAnimation(part, mergedConfig, botData, isWorking)
	elseif animType == "planetary" then
		playPlanetaryAnimation(part, mergedConfig, botData, isWorking)
	end
end

-- ==================== PUBLIC API ====================

function BotAnimator:StartAnimating(botInstance, botId)
	if activeBots[botInstance] then
		return -- Already animating
	end
	
	local config = AnimationConfigs[botId]
	if not config then
		warn("[BotAnimator] No animation config for bot:", botId)
		return
	end
	
	local part = getBasePart(botInstance)
	if not part then
		warn("[BotAnimator] Could not find base part for bot:", botId)
		return
	end
	
	-- Apply float height offset
	if config.floatHeight and config.floatHeight > 0 then
		part.Position = part.Position + Vector3.new(0, config.floatHeight, 0)
	end
	
	-- Store bot data
	local botData = {
		tweens = {},
		thread = nil,
		state = "idle",
		config = config,
		basePosition = part.Position,
		baseOrientation = part.Orientation,
		baseSize = part.Size,
		active = true,
		botId = botId,
	}
	activeBots[botInstance] = botData
	
	-- Setup PointLight if configured
	if config.light then
		local light = part:FindFirstChild("BotLight")
		if not light then
			light = Instance.new("PointLight")
			light.Name = "BotLight"
			light.Parent = part
		end
		light.Color = config.light.color
		light.Brightness = config.light.brightness
		light.Range = config.light.range
	end
	
	-- Start idle animation
	playAnimation(part, config, botData, false)
	
	print("[BotAnimator] Started animating:", botId)
end

function BotAnimator:StopAnimating(botInstance)
	local botData = activeBots[botInstance]
	if not botData then return end
	
	-- Mark as inactive to stop threads
	botData.active = false
	
	-- Cancel all tweens
	cancelTweens(botData)
	
	-- Cancel thread if exists
	if botData.thread then
		task.cancel(botData.thread)
		botData.thread = nil
	end
	
	-- Remove light
	local part = getBasePart(botInstance)
	if part then
		local light = part:FindFirstChild("BotLight")
		if light then
			light:Destroy()
		end
	end
	
	activeBots[botInstance] = nil
	
	print("[BotAnimator] Stopped animating:", botData.botId)
end

function BotAnimator:SetWorkingState(botInstance, isWorking)
	local botData = activeBots[botInstance]
	if not botData then return end
	
	local newState = isWorking and "working" or "idle"
	if botData.state == newState then return end
	
	botData.state = newState
	
	-- Cancel current animations
	cancelTweens(botData)
	if botData.thread then
		task.cancel(botData.thread)
		botData.thread = nil
	end
	
	-- Reset to base position/orientation before starting new animation
	local part = getBasePart(botInstance)
	if part then
		part.Position = botData.basePosition
		part.Orientation = botData.baseOrientation
		part.Size = botData.baseSize
	end
	
	-- Start new animation
	playAnimation(part, botData.config, botData, isWorking)
	
	print("[BotAnimator] Set", botData.botId, "to", newState)
end

-- Get current state of a bot
function BotAnimator:GetState(botInstance)
	local botData = activeBots[botInstance]
	if botData then
		return botData.state
	end
	return nil
end

-- Check if bot is being animated
function BotAnimator:IsAnimating(botInstance)
	return activeBots[botInstance] ~= nil
end

return BotAnimator
