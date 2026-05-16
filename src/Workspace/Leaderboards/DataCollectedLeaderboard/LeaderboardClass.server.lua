--[[
  LeaderboardClass
  Generic leaderboard display for various game statistics
  
  Usage:
  - Place this script inside each leaderboard model
  - Set the boardType StringValue to match Settings.BOARD_TYPES key
  
  Supports both all-time and daily leaderboards.
  Daily leaderboards automatically switch datastores at midnight UTC.
]]

local PlayersService = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(script.Parent.Settings)

local LeaderboardClass = {}
LeaderboardClass.__index = LeaderboardClass


function LeaderboardClass.new(boardModel)
	local new = {}
	setmetatable(new, LeaderboardClass)

	-- Get board type from StringValue in model
	local boardTypeValue = boardModel:FindFirstChild("BoardType")
	if not boardTypeValue or not boardTypeValue:IsA("StringValue") then
		warn("LeaderboardClass: BoardType StringValue not found in model")
		return nil
	end

	local boardConfig = Config.BOARD_TYPES[boardTypeValue.Value]
	if not boardConfig then
		warn("LeaderboardClass: Invalid board type:", boardTypeValue.Value)
		return nil
	end

	new._boardConfig = boardConfig
	new._statPrefix = boardConfig.STAT_PREFIX
	new._boardTitle = boardConfig.BOARD_TITLE
	new._formatValue = boardConfig.FORMAT_VALUE
	new._boardUpdateDelay = Config.LEADERBOARD_UPDATE * 60
	new._doDebug = Config.DO_DEBUG

	new._model = boardModel
	new._datastore = nil
	new._scoreBlock = boardModel.ScoreBlock
	new._headerPart = boardModel.HeaderPart

	new._apiServicesEnabled = false

	new._usernameCache = {}
	new._thumbnailCache = {}
	
	-- Daily board tracking
	new._currentDateStr = nil

	new:_init()

	return new
end


function LeaderboardClass:_init()
	if self._doDebug then
		warn("Leaderboard: Debugging is enabled for", self._boardTitle)
	end

	-- Check if API services are available
	if not self:_checkDataStoreUp() then
		self:_clearBoard()
		self._scoreBlock.NoAPIServices.Warning.Visible = true
		return
	end

	-- Get the ordered datastore (handles both regular and daily boards)
	local datastore = self:_getDatastore()
	if not datastore then
		warn("Failed to load OrderedDataStore for", self._boardTitle)
		self._model:Destroy()
		return
	end

	-- Set the title
	if self._headerPart:FindFirstChild("Title") then
		self._headerPart.Title.TextLabel.Text = self._boardTitle
	end

	-- Check for first place avatar display
	self:_checkFirstPlaceAvatar()

	-- Start update loop
	task.spawn(function()
		self:_updateBoard() -- Update once immediately
		local count = self._boardUpdateDelay
		while true do
			task.wait(1)
			count = count - 1
			if count <= 0 then
				self:_updateBoard()
				count = self._boardUpdateDelay
			end
		end
	end)
end


-- Get current UTC date string
function LeaderboardClass:_getUTCDateString()
	return os.date("!%Y-%m-%d")
end


-- Get the datastore (with date change detection for daily boards)
function LeaderboardClass:_getDatastore()
	if self._boardConfig.IS_DAILY then
		local dateStr = self:_getUTCDateString()
		
		-- Refresh datastore if date changed or first call
		if dateStr ~= self._currentDateStr then
			self._currentDateStr = dateStr
			local datastoreName = self._boardConfig.DATA_STORE_PREFIX .. dateStr
			
			local suc, err = pcall(function()
				self._datastore = DataStoreService:GetOrderedDataStore(datastoreName)
			end)
			
			if not suc then
				warn("LeaderboardClass: Failed to get daily datastore:", err)
				return nil
			end
			
			if self._doDebug then
				print("LeaderboardClass: Switched to daily datastore:", datastoreName)
			end
		end
	else
		-- Regular (all-time) board - only get datastore once
		if not self._datastore then
			local suc, err = pcall(function()
				self._datastore = DataStoreService:GetOrderedDataStore(self._boardConfig.DATA_STORE)
			end)
			
			if not suc then
				warn("LeaderboardClass: Failed to get datastore:", err)
				return nil
			end
		end
	end
	
	return self._datastore
end


function LeaderboardClass:_clearBoard()
	for _, folder in pairs({
		self._scoreBlock.Leaderboard.Names,
		self._scoreBlock.Leaderboard.Photos,
		self._scoreBlock.Leaderboard.Score
		}) do
		for _, item in pairs(folder:GetChildren()) do
			item.Visible = false
		end
	end
end


function LeaderboardClass:_updateBoard()
	if self._doDebug then
		print("Updating board:", self._boardTitle)
	end

	-- Get datastore (handles daily date switching)
	local datastore = self:_getDatastore()
	if not datastore then
		if self._doDebug then
			warn("No datastore available for", self._boardTitle)
		end
		return
	end

	local success, results = pcall(function()
		return datastore:GetSortedAsync(false, 10, 1):GetCurrentPage()
	end)

	if not success or not results then
		if self._doDebug then
			warn("Failed to retrieve top 10 for", self._boardTitle, "Error:", results)
		end
		return
	end

	local sufgui = self._scoreBlock.Leaderboard
	self._scoreBlock.Credits.Enabled = true
	self._scoreBlock.Leaderboard.Enabled = #results ~= 0
	self._scoreBlock.NoDataFound.Enabled = #results == 0
	self:_clearBoard()

	for k, v in pairs(results) do
		-- Extract userid from key (format: "StatPrefix_123456")
		local userid = tonumber(string.sub(v.key, #self._statPrefix + 1))

		local name, thumbnail
		if userid and userid > 0 then
			name = self:_getUsernameAsync(userid)
			thumbnail = self:_getThumbnailAsync(userid)
		else
			-- Handle studio test players
			name = "Studio Test Profile"
			thumbnail = "rbxassetid://11569282129"
		end

		local score = self._formatValue(v.value)

		-- Update display
		sufgui.Names["Name" .. k].Visible = true
		sufgui.Score["Score" .. k].Visible = true
		sufgui.Photos["Photo" .. k].Visible = true
		sufgui.Names["Name" .. k].Text = name
		sufgui.Score["Score" .. k].Text = score
		sufgui.Photos["Photo" .. k].Image = thumbnail

		-- Update first place avatar if enabled
		if k == 1 and self._firstPlaceAvatar then
			task.spawn(function()
				self:_updateFirstPlaceAvatar(userid and userid > 0 and userid or 1)
			end)
		end
	end

	-- Update backside display
	if self._scoreBlock:FindFirstChild("_backside") then
		self._scoreBlock["_backside"]:Destroy()
	end

	local temp = self._scoreBlock.Leaderboard:Clone()
	temp.Parent = self._scoreBlock
	temp.Name = "_backside"
	temp.Face = Enum.NormalId.Back

	if self._doDebug then
		print("Board updated successfully:", self._boardTitle)
	end
end


function LeaderboardClass:_checkDataStoreUp()
	local flagName = "Leaderboard_NoAPIServices_Flag"
	local existingFlag = ServerStorage:FindFirstChild(flagName)

	if existingFlag then
		self._apiServicesEnabled = existingFlag.Value
		return self._apiServicesEnabled
	end

	local status, message = pcall(function()
		DataStoreService:GetDataStore("____PS"):SetAsync("____PS", os.time())
	end)

	if status == false and (
		string.find(message, "404", 1, true) ~= nil or
			string.find(message, "403", 1, true) ~= nil or
			string.find(message, "must publish", 1, true) ~= nil
		) then
		local boolValue = Instance.new("BoolValue")
		boolValue.Name = flagName
		boolValue.Value = false
		boolValue.Parent = ServerStorage
		return false
	end

	self._apiServicesEnabled = true
	local boolValue = Instance.new("BoolValue")
	boolValue.Name = flagName
	boolValue.Value = true
	boolValue.Parent = ServerStorage

	return true
end


function LeaderboardClass:_getUsernameAsync(userid)
	if self._usernameCache[userid] then
		return self._usernameCache[userid]
	end

	local success, result = pcall(function()
		return PlayersService:GetNameFromUserIdAsync(userid)
	end)

	if not success then
		if self._doDebug then
			warn(("Leaderboard: Error retrieving username for userid %d. Cause: %s"):format(userid, result))
		end
		return "Name not found"
	end

	self._usernameCache[userid] = result
	return result
end


function LeaderboardClass:_getThumbnailAsync(userid)
	if self._thumbnailCache[userid] then
		return self._thumbnailCache[userid]
	end

	local success, result = pcall(function()
		return PlayersService:GetUserThumbnailAsync(
			userid,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size150x150
		)
	end)

	if not success then
		if self._doDebug then
			warn(("Leaderboard: Error retrieving thumbnail for userid %d. Cause: %s"):format(userid, result))
		end
		return "rbxassetid://5107154082"
	end

	self._thumbnailCache[userid] = result
	return result
end


function LeaderboardClass:_checkFirstPlaceAvatar()
	local avatarFolder = self._model:FindFirstChild("First Place Avatar")
	if not avatarFolder then
		return
	end

	local rig = avatarFolder:FindFirstChild("Rig")
	local rigModule = avatarFolder:FindFirstChild("PlayAnimationInRig")

	if rig and rigModule then
		self._firstPlaceAvatar = {
			rig = rig,
			module = require(rigModule)
		}
	end
end


function LeaderboardClass:_updateFirstPlaceAvatar(userid)
	if not self._firstPlaceAvatar then
		return
	end

	if self._firstPlaceAvatar.module and self._firstPlaceAvatar.module.SetRigHumanoidDescription then
		self._firstPlaceAvatar.module.SetRigHumanoidDescription(userid)
	end
end


-- Initialize the leaderboard when script runs
local boardModel = script.Parent
if boardModel then
	LeaderboardClass.new(boardModel)
end

return LeaderboardClass
