-- CircleHandler Module
-- Circular progress bar that can be controlled externally
-- Usage: require this module, then call :Show(), :StartProgress(duration), :Cancel(), :Hide()

local TweenService = game:GetService("TweenService")

local CircleHandler = {}
CircleHandler.__index = CircleHandler

-- References
local circleFrame = script.Parent
local leftFrame = circleFrame:WaitForChild("LeftBG"):WaitForChild("LeftFrame")
local rightFrame = circleFrame:WaitForChild("RightBG"):WaitForChild("RightFrame")

-- State
local numValue = Instance.new("NumberValue")
local currentTween = nil

-- Update visuals when numValue changes (0-360 degrees)
numValue.Changed:Connect(function()
	local rightRot = math.clamp(numValue.Value - 180, -180, 0)
	rightFrame.Rotation = rightRot

	if numValue.Value <= 180 then
		leftFrame.Visible = false
	else
		local leftRot = math.clamp(numValue.Value - 360, -180, 0)
		leftFrame.Rotation = leftRot
		leftFrame.Visible = true
	end
end)

-- Show the circle UI
function CircleHandler:Show()
	circleFrame.Visible = true
end

-- Hide the circle UI
function CircleHandler:Hide()
	circleFrame.Visible = false
end

-- Set progress directly (0 to 1)
function CircleHandler:SetProgress(progress)
	progress = math.clamp(progress, 0, 1)
	numValue.Value = progress * 360
end

-- Start animated progress over duration (in seconds)
-- Returns the tween so caller can track completion if needed
function CircleHandler:StartProgress(duration)
	-- Cancel any existing tween
	self:Cancel()

	-- Reset to 0
	numValue.Value = 0

	-- Create and play tween
	local tweenInfo = TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
	currentTween = TweenService:Create(numValue, tweenInfo, {Value = 360})
	currentTween:Play()

	return currentTween
end

-- Cancel current progress and reset
function CircleHandler:Cancel()
	if currentTween then
		currentTween:Cancel()
		currentTween = nil
	end
	numValue.Value = 0
end

-- Reset to 0 without hiding
function CircleHandler:Reset()
	self:Cancel()
end

-- Initialize hidden
circleFrame.Visible = false

return CircleHandler
