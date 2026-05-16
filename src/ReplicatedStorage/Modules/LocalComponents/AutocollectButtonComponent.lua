-- ReplicatedStorage/Modules/LocalComponents/AutocollectButtonComponent.lua
-- Handles the autocollect gamepass button in MainGUI

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)
local Constants = require(ReplicatedStorage.Shared.Constants)

local AutocollectButtonComponent = {}
AutocollectButtonComponent.__index = AutocollectButtonComponent

local player = Players.LocalPlayer

function AutocollectButtonComponent.new(playerClient)
	local self = setmetatable({}, AutocollectButtonComponent)

	self.playerClient = playerClient
	self.player = player
	self.connections = {}
	self.button = nil
	self.hasAutocollect = false

	self:Initialize()

	return self
end

function AutocollectButtonComponent:Initialize()
	-- Get button reference
	local playerGui = player:WaitForChild("PlayerGui")
	local mainGui = playerGui:WaitForChild("MainGUI")
	local rightFrame = mainGui:WaitForChild("RightFrame")
	self.button = rightFrame:FindFirstChild("AutocollectButton")

	if not self.button then
		warn("[AutocollectButtonComponent] AutocollectButton not found")
		return
	end

	-- Connect button click
	local clickConnection = self.button.Activated:Connect(function()
		self:OnButtonClicked()
	end)
	table.insert(self.connections, clickConnection)

	-- Listen for autocollect status from server
	local statusConnection = RemoteService:Connect(RemoteDefinitions.Events.AUTOCOLLECT_STATUS, function(hasAutocollect)
		self:OnStatusReceived(hasAutocollect)
	end)
	if statusConnection then
		table.insert(self.connections, statusConnection)
	end

	-- Also listen for mid-session purchase completion
	local purchaseConnection = MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(plr, gamepassId, wasPurchased)
		if plr == self.player and gamepassId == Constants.Gamepasses.AUTOCOLLECT.id and wasPurchased then
			-- Server will send AUTOCOLLECT_STATUS, but we can hide immediately for responsiveness
			self:OnStatusReceived(true)
		end
	end)
	table.insert(self.connections, purchaseConnection)

	print("[AutocollectButtonComponent] Initialized")
end

function AutocollectButtonComponent:OnButtonClicked()
	if self.hasAutocollect then return end

	local gamepassId = Constants.Gamepasses.AUTOCOLLECT.id
	if gamepassId == 0 then
		warn("[AutocollectButtonComponent] Gamepass ID not configured")
		return
	end

	-- Prompt gamepass purchase directly from client
	MarketplaceService:PromptGamePassPurchase(self.player, gamepassId)
end

function AutocollectButtonComponent:OnStatusReceived(hasAutocollect)
	self.hasAutocollect = hasAutocollect

	if self.button then
		self.button.Visible = not hasAutocollect
	end

	print("[AutocollectButtonComponent] Status received:", hasAutocollect)
end

function AutocollectButtonComponent:Cleanup()
	for _, connection in ipairs(self.connections) do
		if connection and connection.Connected then
			connection:Disconnect()
		end
	end
	self.connections = {}
	self.button = nil
end

return AutocollectButtonComponent