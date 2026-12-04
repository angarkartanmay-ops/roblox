--!strict
-- The kill boards and the GODLIKE list, shared across every server.
--
--   Round     this server's current 2-minute round (RoundService fills it)
--   Today     a MemoryStore sorted map per UTC day: round kills added up across all servers. The
--             day's Top 50 Ascend (RoundService checks after every round).
--   All-Time  an OrderedDataStore of each soul's lifetime kills.
--   GODLIKE   a DataStore list of souls who landed the last hit on the Master God, each with an
--             expiry 30 days out. Their names animate in gold on every board and nameplate.
--
-- Every cloud call is pcall-wrapped. When MemoryStore or DataStores are unreachable (Studio without
-- API access), the boards fall back to this server's own numbers so the UI still works.

local DataStoreService = game:GetService("DataStoreService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Rounds = require(ReplicatedStorage.Shared.Rounds)
local Net = require("../Lib/Net")
local DataService = require("./DataService")

type Entry = Rounds.Entry

local LeaderboardService = {}

local PREFIX = if RunService:IsStudio() then "HiganStudio_" else "Higan_"
local DAILY_TTL = 2 * Rounds.DAY
local REFRESH = 15
local ALL_TIME_PUSH = 60
local GODLIKE_KEY = "list"
local GODLIKE_TTL = 30 * Rounds.DAY

local allTimeStore: OrderedDataStore? = nil
local godlikeStore: DataStore? = nil

local roundBoard: { Entry } = {}
local dailyBoard: { Entry } = {}
local allTimeBoard: { Entry } = {}
local godlike: { { u: number, n: string, t: number } } = {}
local localDaily: { [string]: { [number]: Entry } } = {} -- fallback when MemoryStore is down
local names: { [number]: string } = {}
local cloudDaily = true -- false for good only in MEMORY mode (no API access)
local cloudPausedUntil = 0 -- a MemoryStore hiccup pauses the cloud board, then it is retried
local CLOUD_RETRY = 300
local pendingDaily: { [number]: { name: string, kills: number, day: string } } = {} -- kills to resend

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then
		return cached
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
		return player.DisplayName
	end
	local ok, result = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local name = if ok and type(result) == "string" then result else `Soul {userId}`
	names[userId] = name
	return name
end

local function cloudUp(): boolean
	return cloudDaily and os.clock() >= cloudPausedUntil
end

local function pauseCloud(reason: string)
	warn(`[Boards] daily MemoryStore failed ({reason}); this server's board for {CLOUD_RETRY}s, then retry`)
	cloudPausedUntil = os.clock() + CLOUD_RETRY
end

local function dailyMap(t: number): MemoryStoreSortedMap?
	local ok, map = pcall(function()
		return MemoryStoreService:GetSortedMap(PREFIX .. Rounds.dayKey(t))
	end)
	return if ok then map else nil
end

local function godlikeIds(t: number): { [string]: number }
	local out: { [string]: number } = {}
	for _, entry in godlike do
		if entry.t > t then
			out[tostring(entry.u)] = entry.t
		end
	end
	return out
end

---------------------------------------------------------------------------------------------------
-- Broadcast

local function payload()
	local t = now()
	return {
		round = roundBoard,
		daily = dailyBoard,
		allTime = allTimeBoard,
		godlike = godlikeIds(os.time()),
		roundId = Rounds.id(t),
		phase = Rounds.phase(t),
		endsAt = t + Rounds.remaining(t),
		day = Rounds.day(t),
	}
end

function LeaderboardService.broadcast()
	Net.Boards:FireAllClients("boards", payload())
end

function LeaderboardService.sendTo(player: Player)
	Net.Boards:FireClient(player, "boards", payload())
end

---------------------------------------------------------------------------------------------------
-- Round board (RoundService)

function LeaderboardService.setRound(entries: { Entry })
	roundBoard = Rounds.rank(entries, Rounds.TOP_N)
end

---------------------------------------------------------------------------------------------------
-- Today

-- One increment on the cross-server board. Returns whether it landed (a failure pauses the cloud).
local function cloudAdd(map: MemoryStoreSortedMap, userId: number, name: string, kills: number): boolean
	local ok, err = pcall(function()
		map:UpdateAsync(tostring(userId), function(_value: any, sortKey: any)
			local old = if type(sortKey) == "number" then sortKey else 0
			return name, old + kills
		end, DAILY_TTL)
	end)
	if not ok then
		pauseCloud(tostring(err))
	end
	return ok
end

local function queueDaily(userId: number, name: string, kills: number, day: string)
	if not cloudDaily then
		return
	end
	local pending = pendingDaily[userId]
	if pending and pending.day == day then
		pending.kills += kills
		pending.name = name
	else
		pendingDaily[userId] = { name = name, kills = kills, day = day }
	end
end

-- Add a round's kills to today's board. Yields. This server's copy is always kept (the fallback
-- board while the MemoryStore is down); kills the cloud missed are queued and resent.
function LeaderboardService.addDaily(userId: number, name: string, kills: number)
	if kills <= 0 then
		return
	end
	local t = now()
	names[userId] = name
	local key = Rounds.dayKey(t)
	local day = localDaily[key]
	if not day then
		day = {}
		-- a new day: yesterday's fallback board is no longer shown, so let it go
		table.clear(localDaily)
		localDaily[key] = day
	end
	local entry: Entry = day[userId] or { userId = userId, name = name, score = 0 }
	entry.score += kills
	entry.name = name
	day[userId] = entry

	local map = if cloudUp() then dailyMap(t) else nil
	if not map or not cloudAdd(map, userId, name, kills) then
		queueDaily(userId, name, kills, key)
	end
end

-- Re-read today's top 50. Yields.
function LeaderboardService.refreshDaily(): { Entry }
	local t = now()
	local map = if cloudUp() then dailyMap(t) else nil
	if map and next(pendingDaily) then
		-- the MemoryStore is back: resend today's kills scored while it was down
		local today = Rounds.dayKey(t)
		local queued = pendingDaily
		pendingDaily = {}
		for userId, pending in queued do
			if pending.day == today and not (cloudUp() and cloudAdd(map, userId, pending.name, pending.kills)) then
				queueDaily(userId, pending.name, pending.kills, pending.day)
			end
		end
	end
	if map and cloudUp() then
		local ok, items = pcall(function()
			return map:GetRangeAsync(Enum.SortDirection.Descending, Rounds.TOP_N)
		end)
		if ok and type(items) == "table" then
			local list: { Entry } = {}
			for _, item in items :: { any } do
				local userId = tonumber(item.key)
				if userId then
					table.insert(list, {
						userId = userId,
						name = if type(item.value) == "string" then item.value else nameOf(userId),
						score = if type(item.sortKey) == "number" then item.sortKey else 0,
					})
				end
			end
			dailyBoard = Rounds.rank(list, Rounds.TOP_N)
			return dailyBoard
		end
		pauseCloud(tostring(items))
	end
	local list: { Entry } = {}
	local today: { [number]: Entry } = localDaily[Rounds.dayKey(t)] or {}
	for _, entry in today do
		table.insert(list, table.clone(entry))
	end
	dailyBoard = Rounds.rank(list, Rounds.TOP_N)
	return dailyBoard
end

function LeaderboardService.daily(): { Entry }
	return dailyBoard
end

---------------------------------------------------------------------------------------------------
-- All-Time

local function pushAllTime()
	local store = allTimeStore
	for _, player in Players:GetPlayers() do
		local data = DataService.get(player)
		if data and data.killsAllTime > 0 then
			names[player.UserId] = player.DisplayName
			if store then
				pcall(function()
					store:SetAsync(tostring(player.UserId), data.killsAllTime)
				end)
			end
		end
	end
end

local function refreshAllTime()
	local store = allTimeStore
	local list: { Entry } = {}
	local fromCloud = false
	if store then
		local ok, pages = pcall(function()
			return store:GetSortedAsync(false, Rounds.TOP_N)
		end)
		if ok and pages then
			local pageOk, page = pcall(function()
				return pages:GetCurrentPage()
			end)
			if pageOk then
				fromCloud = true
				for _, item in page do
					local userId = tonumber(item.key)
					if userId then
						table.insert(list, { userId = userId, name = nameOf(userId), score = item.value })
					end
				end
			end
		end
	end
	if not fromCloud then
		for _, player in Players:GetPlayers() do
			local data = DataService.get(player)
			if data then
				table.insert(list, { userId = player.UserId, name = player.DisplayName, score = data.killsAllTime })
			end
		end
	end
	allTimeBoard = Rounds.rank(list, Rounds.TOP_N)
end

---------------------------------------------------------------------------------------------------
-- GODLIKE

local function refreshGodlike()
	local store = godlikeStore
	if not store then
		return
	end
	local ok, list = pcall(function()
		return store:GetAsync(GODLIKE_KEY)
	end)
	if ok and type(list) == "table" then
		local clean = {}
		for _, entry in list :: { any } do
			if type(entry) == "table" and type(entry.u) == "number" and type(entry.t) == "number" then
				table.insert(clean, { u = entry.u, n = tostring(entry.n), t = entry.t })
			end
		end
		godlike = clean
	end
end

-- Crown a soul GODLIKE until `untilTime` (os.time). Yields. `persist` false only updates this
-- server's copy (other servers hearing the news: the crowning server already wrote the store).
function LeaderboardService.addGodlike(userId: number, name: string, untilTime: number, persist: boolean?)
	local t = os.time()
	local filtered = {}
	for _, entry in godlike do
		if entry.u ~= userId and entry.t > t then
			table.insert(filtered, entry)
		end
	end
	table.insert(filtered, { u = userId, n = name, t = untilTime })
	godlike = filtered
	local store = if persist == false then nil else godlikeStore
	if store then
		pcall(function()
			store:UpdateAsync(GODLIKE_KEY, function(old: any)
				local list = {}
				if type(old) == "table" then
					for _, entry in old do
						if
							type(entry) == "table"
							and entry.u ~= userId
							and type(entry.t) == "number"
							and entry.t > t
						then
							table.insert(list, entry)
						end
					end
				end
				table.insert(list, { u = userId, n = name, t = untilTime })
				while #list > 100 do
					table.remove(list, 1)
				end
				return list
			end)
		end)
	end
	LeaderboardService.broadcast()
end

function LeaderboardService.isGodlike(userId: number): boolean
	local t = os.time()
	for _, entry in godlike do
		if entry.u == userId and entry.t > t then
			return true
		end
	end
	return false
end

LeaderboardService.GODLIKE_TTL = GODLIKE_TTL

---------------------------------------------------------------------------------------------------

function LeaderboardService.init(_self: any)
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore(PREFIX .. "KillsAllTime")
	end)
	allTimeStore = if ok then store else nil
	local ok2, store2 = pcall(function()
		return DataStoreService:GetDataStore(PREFIX .. "Godlike")
	end)
	godlikeStore = if ok2 then store2 else nil
end

function LeaderboardService.start(_self: any)
	DataService.waitReady()
	if DataService.isMemoryMode() then
		-- no API access: every cloud board would only error; stay on this server's numbers
		allTimeStore = nil
		godlikeStore = nil
		cloudDaily = false
	end
	Players.PlayerAdded:Connect(function(player)
		names[player.UserId] = player.DisplayName
		task.delay(3, LeaderboardService.sendTo, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		local data = DataService.get(player)
		local store = allTimeStore
		if data and store and data.killsAllTime > 0 then
			task.spawn(pcall, function()
				store:SetAsync(tostring(player.UserId), data.killsAllTime)
			end)
		end
	end)
	DataService.onChanged(function(player, data)
		-- a godlike profile on a server that has not read the list yet
		if data.godlikeUntil > os.time() and not LeaderboardService.isGodlike(player.UserId) then
			table.insert(godlike, { u = player.UserId, n = player.DisplayName, t = data.godlikeUntil })
		end
	end)
	DataService.onLoaded(function(player, data)
		if data.godlikeUntil > os.time() and not LeaderboardService.isGodlike(player.UserId) then
			table.insert(godlike, { u = player.UserId, n = player.DisplayName, t = data.godlikeUntil })
		end
	end)

	refreshGodlike()
	LeaderboardService.refreshDaily()
	refreshAllTime()
	LeaderboardService.broadcast()

	local sincePush = 0
	while true do
		task.wait(REFRESH)
		sincePush += REFRESH
		if sincePush >= ALL_TIME_PUSH then
			sincePush = 0
			pushAllTime()
			refreshAllTime()
			refreshGodlike()
		end
		LeaderboardService.refreshDaily()
		LeaderboardService.broadcast()
	end
end

return LeaderboardService
