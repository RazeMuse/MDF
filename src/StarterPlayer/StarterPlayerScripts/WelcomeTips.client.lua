-- WelcomeTips
-- Displays welcome messages in chat when player joins
-- Place in StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local player = Players.LocalPlayer

-- Wait for character to load, then brief pause so player is oriented
player.CharacterAdded:Wait()
task.wait(1)

-- Get the default text channel
local textChannel = TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral")

-- Define welcome messages with colors
local messages = {
	'<font color="rgb(93, 173, 226)">👋 Welcome to Data Farm, ' .. player.Name .. '! Happy farming! 🌾</font>',
	'<font color="rgb(255, 215, 0)">💡 Keep upgrading your Cubes and Bots to farm data faster! 📈</font>',
	'<font color="rgb(255, 165, 0)">⚔️ Use your StealBot to raid others for data, and your Bat to fling away raiders! 🏏</font>',
}

-- Display messages with 0.5s delay between each
for i, message in ipairs(messages) do
	task.spawn(function()
		task.wait((i - 1) * 0.5)
		pcall(function()
			textChannel:DisplaySystemMessage(message)
		end)
	end)
end
