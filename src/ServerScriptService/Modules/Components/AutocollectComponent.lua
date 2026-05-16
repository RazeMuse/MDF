-- ServerScriptService/Modules/Components/AutocollectComponent.lua
-- Handles autocollect gamepass functionality

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseComponent = require(script.Parent.BaseComponent)
local BaseManager = require(ServerScriptService.Systems.BaseManager)
local PurchaseManager = require(ServerScriptService.Systems.PurchaseManager)
local Constants = require(ReplicatedStorage.Shared.Constants)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RemoteDefinitions = require(ReplicatedStorage.Shared.RemoteDefinitions)
local RemoteService = require(ReplicatedStorage.Modules.RemoteService)

local AutocollectComponent = setmetatable({}, BaseComponent)
AutocollectComponent.__index = AutocollectComponent

function AutocollectComponent.new(playerServer)
	local self = BaseComponent.new(playerServer)
	setmetatable(self, AutocollectComponent)

	self.componentName = "AutocollectComponent"
	self.hasAutocollect = false
	self.autocollectLoop = nil
	self.proximityPrompt = nil
	self.collectLabel = nil
	self.dataSignpost = nil

	self:Initialize()

	return self
end

function AutocollectComponent:Initialize()
	BaseComponent.Initialize(self)

	-- Get signpost reference from player's base
	local baseNumber = self.playerServer:GetBaseNumber()
	local baseModel = BaseManager:GetBaseModel(baseNumber)

	if baseModel then
		self.dataSignpost = baseModel:FindFirstChild("DataSignpost")
	end

	-- Setup ProximityPrompt
	self:SetupProximityPrompt()

	-- Cache the collect label reference
	self:CacheCollectLabel()

	-- Listen for autocollect enabled event (from PurchaseManager)
	local autocollectConnection = GameEvents.AutocollectEnabled.Event:Connect(function(player)
		if player == self.player then
			print("enabling from event")
			self:EnableAutocollect()
		end
	end)
	self:AddConnection(autocollectConnection)

	-- Check if player already owns the gamepass (on join)
	task.defer(function()
		self:CheckGamepassOwnership()
	end)

	print("[AutocollectComponent] Initialized for", self.player.Name)
end

function AutocollectComponent:CacheCollectLabel()
	if not self.dataSignpost then return end

	local head = self.dataSignpost:FindFirstChild("Head")
	if not head then return end

	local surfaceGui = head:FindFirstChild("SurfaceGui")
	if not surfaceGui then return end

	local mainFrame = surfaceGui:FindFirstChild("MainFrame")
	if not mainFrame then return end

	self.collectLabel = mainFrame:FindFirstChild("CollectLabel")
end

function AutocollectComponent:CheckGamepassOwnership()
	local gamepassId = Constants.Gamepasses.AUTOCOLLECT.id
	if gamepassId == 0 then
		warn("[AutocollectComponent] Gamepass ID not configured")
		return
	end

	if PurchaseManager.PlayerOwnsGamePass(self.player, gamepassId) then
		print("enabling from here")
		self:EnableAutocollect()
	end
end

function AutocollectComponent:SetupProximityPrompt()
	if not self.dataSignpost then return end

	local head = self.dataSignpost:FindFirstChild("Head")
	if not head then return end

	local proximityPrompt = head:FindFirstChild("ProximityPrompt")
	if not proximityPrompt then return end

	self.proximityPrompt = proximityPrompt

	-- Configure prompt
	proximityPrompt.ActionText = "Purchase"
	proximityPrompt.ObjectText = "Auto-Collect"
	proximityPrompt.HoldDuration = 0
	proximityPrompt.MaxActivationDistance = 10
	proximityPrompt.RequiresLineOfSight = false

	-- Connect prompt triggered
	local promptConnection = proximityPrompt.Triggered:Connect(function(playerWhoTriggered)
		-- Only respond to the base owner
		if playerWhoTriggered == self.player then
			self:PromptGamepassPurchase()
		end
	end)
	self:AddConnection(promptConnection)

	-- Update prompt visibility based on ownership
	self:UpdatePromptVisibility()
end

function AutocollectComponent:PromptGamepassPurchase()
	if self.hasAutocollect then return end

	local gamepassId = Constants.Gamepasses.AUTOCOLLECT.id
	if gamepassId == 0 then
		warn("[AutocollectComponent] Gamepass ID not configured")
		return
	end

	PurchaseManager.PromptGamePass(self.player, gamepassId)
end

function AutocollectComponent:EnableAutocollect()
	if self.hasAutocollect then return end

	self.hasAutocollect = true
	print("[AutocollectComponent] Enabled for player:", self.player.Name)

	-- Notify client to hide button
	RemoteService:FireClient(self.player, RemoteDefinitions.Events.AUTOCOLLECT_STATUS, true)

	-- Update prompt visibility (hide it)
	self:UpdatePromptVisibility()

	-- Update label to show "Auto-Collecting"
	self:UpdateCollectLabel()

	-- Start autocollect loop
	self:StartAutocollectLoop()
end

function AutocollectComponent:UpdatePromptVisibility()
	if self.proximityPrompt then
		-- Hide prompt if player owns autocollect
		self.proximityPrompt.Enabled = not self.hasAutocollect
	end
end

function AutocollectComponent:UpdateCollectLabel()
	if self.collectLabel then
		if self.hasAutocollect then
			self.collectLabel.Text = "Auto-Collecting"
		else
			self.collectLabel.Text = "Collect"
		end
	end
end

function AutocollectComponent:StartAutocollectLoop()
	local interval = Constants.Gamepasses.AUTOCOLLECT.interval

	self.autocollectLoop = task.spawn(function()
		while self.hasAutocollect and self:IsPlayerValid() do
			task.wait(interval)

			-- Get DataFarmComponent and collect all
			local dataFarmComponent = self.playerServer:GetComponent("DataFarm")
			if dataFarmComponent then
				local collected = dataFarmComponent:CollectAllCubes(true) -- silent = true
				if collected > 0 then
					print("[AutocollectComponent] Collected", collected, "data for", self.player.Name)
				end
			end
		end
	end)

	-- Store for cleanup
	self:AddConnection({
		Connected = true,
		Disconnect = function()
			if self.autocollectLoop then
				task.cancel(self.autocollectLoop)
				self.autocollectLoop = nil
			end
		end
	})
end

function AutocollectComponent:Cleanup()
	-- Stop autocollect loop
	self.hasAutocollect = false

	-- Clear references
	self.proximityPrompt = nil
	self.collectLabel = nil
	self.dataSignpost = nil
	self.autocollectLoop = nil

	BaseComponent.Cleanup(self)
end

return AutocollectComponent