--[[
	TopbarController
	Creates TopbarPlus icons for game UI toggles (Inventory, etc.)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Wait for TopbarPlus
local Icon = require(ReplicatedStorage:WaitForChild("TopbarPlus"):WaitForChild("Icon"))

-- Wait for Custom Inventory GUI and its BindableFunction
local customInventoryGui = playerGui:WaitForChild("Custom Inventory")
local inventoryController = customInventoryGui:WaitForChild("InventoryController")
local toggleInventoryBF = inventoryController:WaitForChild("ToggleInventoryBF")
local inventoryFrame = customInventoryGui:WaitForChild("Inventory")

-- Create Inventory Icon
local inventoryIcon = Icon.new()
	:setName("InventoryIcon")
	:setImage("rbxassetid://135273755533681")
	:setImageScale(1) -- Scale multiplier (1 = default, 1.3 = 30% larger)
	:setOrder(1)
	:setAlignment("Right")

-- Track if we're programmatically updating to avoid loops
local isUpdating = false

-- Handle icon click - toggle inventory
inventoryIcon:bindEvent("selected", function()
	if isUpdating then return end
	isUpdating = true
	
	if not inventoryFrame.Visible then
		toggleInventoryBF:Invoke()
	end
	
	isUpdating = false
end)

inventoryIcon:bindEvent("deselected", function()
	if isUpdating then return end
	isUpdating = true
	
	if inventoryFrame.Visible then
		toggleInventoryBF:Invoke()
	end
	
	isUpdating = false
end)

-- Sync icon state when inventory visibility changes (e.g., clicking outside to close)
inventoryFrame:GetPropertyChangedSignal("Visible"):Connect(function()
	if isUpdating then return end
	isUpdating = true
	
	if inventoryFrame.Visible then
		inventoryIcon:select()
	else
		inventoryIcon:deselect()
	end
	
	isUpdating = false
end)

-- Initial sync
if inventoryFrame.Visible then
	inventoryIcon:select()
end
