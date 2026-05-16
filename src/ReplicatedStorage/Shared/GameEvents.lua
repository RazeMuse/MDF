-- ReplicatedStorage/Shared/GameEvents.lua
-- Centralized event system for SERVER-SIDE communication
-- Use BindableEvents for server-to-server component communication

local GameEvents = {}

-- === CORE EVENTS ===
GameEvents.BaseAssigned = Instance.new("BindableEvent")   -- Fired when player gets a base
GameEvents.BaseReleased = Instance.new("BindableEvent")   -- Fired when player leaves
GameEvents.ProfileLoaded = Instance.new("BindableEvent")  -- Fired when profile data is ready
GameEvents.PlayerLikesUpdated = Instance.new("BindableEvent") -- Fired when a player's likes change

-- === GAME EVENTS (add as needed) ===
GameEvents.ItemPlaced = Instance.new("BindableEvent")   -- Fired when bot/cube placed
GameEvents.ItemRemoved = Instance.new("BindableEvent")  -- Fired when bot/cube removed
GameEvents.ItemsRestored = Instance.new("BindableEvent") -- Fired when PlacementComponent finishes restoring saved items

-- === RAID EVENTS ===
GameEvents.PlayerFlung = Instance.new("BindableEvent")  -- Fired when bat flings someone (breaks sap connection)

-- === GAMEPASS EVENTS ===
GameEvents.AutocollectEnabled = Instance.new("BindableEvent")  -- Fired when player gets autocollect (on join or purchase)

-- Make the table read-only
setmetatable(GameEvents, {
	__index = function(self, key)
		return rawget(self, key)
	end,
	__newindex = function()
		error("Attempt to modify GameEvents table")
	end
})

return GameEvents
