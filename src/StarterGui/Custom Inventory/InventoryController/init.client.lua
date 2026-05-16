-- services
local StarterGui = game:GetService("StarterGui")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")
local camera = workspace.CurrentCamera

-- references
local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")

-- DISABLE BASIC ROBLOX HOTBAR
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)

local CustomInventoryGUI = script.Parent
local hotBar = CustomInventoryGUI.hotBar
local Inventory = CustomInventoryGUI.Inventory
local toolButton = script.toolButton

local inventoryHandler = require(script.SETTINGS)

-- Center inventory frame on screen
Inventory.AnchorPoint = Vector2.new(0.5, 0.5)
Inventory.Position = UDim2.fromScale(0.5, 0.5)

-- function to show slots
local function showSlots()
	for index = 1, inventoryHandler.slotAmount do
		local toolObject = inventoryHandler.OBJECTS.HotBar[index]
		if not toolObject and not hotBar:FindFirstChild(index) then
			local frame = toolButton:Clone()
			frame.toolName.Text = ""
			frame.toolAmount.Text = ""
			frame.toolNumber.Text = index
			frame.Name = index
			frame.Size = UDim2.fromScale(1, 1)
			frame.Parent = hotBar
		end
	end
end

-- remove empty slots
local function removeEmptySlots()
	for index = 1, inventoryHandler.slotAmount do
		local toolObject = inventoryHandler.OBJECTS.HotBar[index]
		local toolFrame = hotBar:FindFirstChild(index)
		if not toolObject and toolFrame then
			toolFrame:Destroy()
		end
	end
end

-- manage inventory toggle
local function manageInventory(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		Inventory.Visible = not Inventory.Visible
		local currentState = Inventory.Visible

		inventoryHandler:removeCurrentDescription()
		if currentState then
			showSlots()
			CustomInventoryGUI.openButton.Position = UDim2.fromScale(0.5,0.5)
			CustomInventoryGUI.openButton.info.Text = "(') close inventory"
		else
			if not inventoryHandler.SETTINGS.SHOW_EMPTY_TOOL_FRAMES_IN_HOTBAR then
				removeEmptySlots()
			end
			CustomInventoryGUI.openButton.Position = UDim2.fromScale(0.5,0.909)
			CustomInventoryGUI.openButton.info.Text = "(') open inventory"
		end
	end
end

-- search function
local function searchTool()
	inventoryHandler:searchTool()
end

-- new tool added
local function newTool(tool)
	if tool:IsA("Tool") then
		print("[InventoryController] newTool called for:", tool.Name)
		inventoryHandler:newTool(tool)
	end
end

-- reload inventory
local function reloadInventory(character)
	print("[InventoryController] reloadInventory called")
	inventoryHandler.currentlyEquipped = nil
	backpack = player:WaitForChild("Backpack")
	
	-- Debug: Print backpack identity
	print("[InventoryController] Using Backpack:", backpack:GetFullName())
	print("[InventoryController] Player:", player.Name, "UserId:", player.UserId)
	print("[InventoryController] Character:", character and character:GetFullName() or "nil")

	-- Scan existing tools
	local children = backpack:GetChildren()
	print("[InventoryController] Backpack has", #children, "children")
	
	for _, tool in pairs(children) do
		if tool:IsA("Tool") then
			newTool(tool)
		end
	end

	-- Listen for new tools
	backpack.ChildAdded:Connect(function(child)
		print("[InventoryController] ChildAdded fired:", child.Name)
		newTool(child)
	end)
	
	character.ChildAdded:Connect(function(child)
		print("[InventoryController] Character ChildAdded:", child.Name)
		newTool(child)
	end)
end

-- update HUD
local function updateHudPosition()
	local slotSize = UDim2.fromOffset(50, 50)
	Inventory.Frame.Grid.CellSize = slotSize
end

-- get equipped tool
local function getToolEquipped()
	local character = player.Character
	return character and character:FindFirstChildOfClass("Tool")
end

-- scroll hotbar (disabled)
UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseWheel and inventoryHandler.SETTINGS.SCROLL_HOTBAR_WITH_WHEEL then
		-- disabled
	end
end)

-- toggle inventory function
local function toggleInventory()
	Inventory.Visible = not Inventory.Visible
	local currentState = Inventory.Visible

	inventoryHandler:removeCurrentDescription()
	if currentState then
		showSlots()
		CustomInventoryGUI.openButton.Position = UDim2.fromScale(0.5,0.5)
		CustomInventoryGUI.openButton.info.Text = "(') close inventory"
	else
		if not inventoryHandler.SETTINGS.SHOW_EMPTY_TOOL_FRAMES_IN_HOTBAR then
			removeEmptySlots()
		end
		CustomInventoryGUI.openButton.Position = UDim2.fromScale(0.5,0.909)
		CustomInventoryGUI.openButton.info.Text = "(') open inventory"
	end
end

local toggleInventoryBF = script:WaitForChild("ToggleInventoryBF")
toggleInventoryBF.OnInvoke = toggleInventory

-- click/tap outside inventory to hide
UserInputService.InputBegan:Connect(function(input, gameProcessedEvent)
	if not gameProcessedEvent and Inventory.Visible then
		if input.UserInputType == Enum.UserInputType.MouseButton1 
			or input.UserInputType == Enum.UserInputType.Touch then

			local mousePos = input.Position
			local framePos = Inventory.AbsolutePosition
			local frameSize = Inventory.AbsoluteSize

			if mousePos.X < framePos.X or mousePos.X > framePos.X + frameSize.X
				or mousePos.Y < framePos.Y or mousePos.Y > framePos.Y + frameSize.Y then
				toggleInventory()
			end
		end
	end
end)

-- ==============================
-- INITIALIZATION (simple, like working game)
-- ==============================
print("[InventoryController] === INITIALIZATION ===")

updateHudPosition()
reloadInventory(player.Character or player.CharacterAdded:Wait())

camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateHudPosition)
player.CharacterAdded:Connect(reloadInventory)
Inventory.SearchBox:GetPropertyChangedSignal("Text"):Connect(searchTool)

if inventoryHandler.SETTINGS.SHOW_EMPTY_TOOL_FRAMES_IN_HOTBAR then showSlots() end
if inventoryHandler.SETTINGS.INVENTORY_KEYBIND then
	ContextActionService:BindAction("manageInventory", manageInventory, false, inventoryHandler.SETTINGS.INVENTORY_KEYBIND)
end
if inventoryHandler.SETTINGS.OPEN_BUTTON then
	CustomInventoryGUI.openButton.MouseButton1Down:Connect(toggleInventory)
else
	CustomInventoryGUI.openButton.Visible = false
end

print("[InventoryController] === READY ===")
