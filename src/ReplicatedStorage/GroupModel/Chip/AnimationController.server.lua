local TweenService = game:GetService("TweenService")

local chip = script.Parent
local basePosition = chip.Position
local baseRotation = chip.Orientation

-- Animation settings
local BOB_HEIGHT = 0.5
local BOB_TIME = 1.5
local SOMERSAULT_INTERVAL = 5
local SOMERSAULT_TIME = 0.6

-- Tween info
local bobUpInfo = TweenInfo.new(BOB_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local bobDownInfo = TweenInfo.new(BOB_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local somersaultInfo = TweenInfo.new(SOMERSAULT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local isSomersaulting = false

-- Bob animation loop
local function startBobbing()
	while true do
		if isSomersaulting then
			task.wait(0.1)
			continue
		end
		
		-- Bob up
		local bobUp = TweenService:Create(chip, bobUpInfo, {
			Position = Vector3.new(basePosition.X, basePosition.Y + BOB_HEIGHT, basePosition.Z)
		})
		bobUp:Play()
		bobUp.Completed:Wait()
		
		if isSomersaulting then continue end
		
		-- Bob down
		local bobDown = TweenService:Create(chip, bobDownInfo, {
			Position = basePosition
		})
		bobDown:Play()
		bobDown.Completed:Wait()
	end
end

-- Somersault animation
local function doSomersault()
	isSomersaulting = true
	
	-- Quick flip (360 degrees on X axis)
	local startOrientation = chip.Orientation
	local somersault = TweenService:Create(chip, somersaultInfo, {
		Orientation = Vector3.new(startOrientation.X + 360, startOrientation.Y, startOrientation.Z)
	})
	somersault:Play()
	somersault.Completed:Wait()
	
	-- Reset orientation to avoid accumulating rotation values
	chip.Orientation = baseRotation
	
	isSomersaulting = false
end

-- Somersault timer
local function startSomersaultTimer()
	while true do
		task.wait(SOMERSAULT_INTERVAL)
		doSomersault()
	end
end

-- Start both animations
task.spawn(startBobbing)
task.spawn(startSomersaultTimer)
