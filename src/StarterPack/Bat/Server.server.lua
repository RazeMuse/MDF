local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local debounce = {}
local tracks = {} -- Store animation tracks per player

local handle = script.Parent.Handle
local canHit = true
local swinging = false

script.Parent.ToolEquippedUnequipped.OnServerEvent:Connect(function(plr, equipped)
	local char = plr.Character
	if not char then return end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	tracks[plr] = tracks[plr] or {}

	if equipped then
		local equipTrack = animator:LoadAnimation(script.Parent.Animations.equip)
		equipTrack.Priority = Enum.AnimationPriority.Action3
		equipTrack:Play()
		tracks[plr].equip = equipTrack
	else
		if tracks[plr] and tracks[plr].equip then
			tracks[plr].equip:Stop()
		end
	end
end)

script.Parent.ToolActivated.OnServerEvent:Connect(function(plr)
	if debounce[plr] then return end
	debounce[plr] = true
	task.delay(0.3, function()
		debounce[plr] = false
	end)

	local char = plr.Character
	if not char then return end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	
	if swinging then return end
	
	swinging = true
	
	local useTrack = animator:LoadAnimation(script.Parent.Animations.use)
	useTrack.Priority = Enum.AnimationPriority.Action4
	useTrack:Play()
	tracks[plr] = tracks[plr] or {}
	tracks[plr].use = useTrack
	useTrack.Ended:Connect(function()
		swinging = false
		canHit = true
	end)
end)


handle.Touched:Connect(function(hit)
	if not swinging then return end
	local targetHum = hit.Parent:FindFirstChild("Humanoid")
	if targetHum then
		-- Don't hit self
		if targetHum.Parent == script.Parent.Parent then return end
		if canHit then
			canHit = false

			local attackerChar = script.Parent.Parent
			local attackerRoot = attackerChar and attackerChar:FindFirstChild("HumanoidRootPart")
			local targetRoot = targetHum.Parent:FindFirstChild("HumanoidRootPart")

			if attackerRoot and targetRoot then
				-- Calculate knockback direction (away from attacker)
				local direction = (targetRoot.Position - attackerRoot.Position).Unit
				
				-- Take network ownership for players
				local targetPlayer = game.Players:GetPlayerFromCharacter(targetHum.Parent)
				if targetPlayer then
					targetRoot:SetNetworkOwner(nil)
				end
				
				-- Lift them slightly off ground first to avoid clipping
				targetRoot.CFrame = targetRoot.CFrame + Vector3.new(0, 2, 0)
				
				-- Use Physics state (less resistance than FallingDown)
				targetHum:ChangeState(Enum.HumanoidStateType.Physics)
				
				-- Set velocity directly for snappy knockback
				local knockbackSpeed = 40
				local upwardSpeed = 25
				targetRoot.AssemblyLinearVelocity = Vector3.new(
					direction.X * knockbackSpeed,
					upwardSpeed,
					direction.Z * knockbackSpeed
				)

				-- Notify RaidManager that this player was flung (breaks steal connection)
				if targetPlayer then
					GameEvents.PlayerFlung:Fire(targetPlayer)
				end
				-- Let them recover after delay
				task.delay(1.5, function()
					if targetHum and targetHum.Parent then
						targetHum:ChangeState(Enum.HumanoidStateType.GettingUp)
						-- Return network ownership to player
						if targetPlayer and targetRoot then
							targetRoot:SetNetworkOwner(targetPlayer)
						end
					end
				end)
			end
		end
	end
end)