--!strict
-- Saved souls. One session-locked DataStore record per player (`User_<id>`): loaded on join, held in
-- memory, auto-saved with jitter, saved on leave and on shutdown. The lock stops two servers owning
-- the same soul at once (a teleport to the Rift, a fast rejoin), which is what duplicates items.
-- Pattern: roblox-data-stores/references/raw-datastore.md (the game takes no Wally packages).
--
-- When DataStores are unreachable (Studio without "Enable Studio Access to API Services", or a
-- network that breaks the TLS to Roblox) the server falls back to MEMORY mode: profiles start fresh
-- and are not saved, with a warning, so the game still plays.
--
-- Display fields are mirrored to Player attributes (SoulPoints, Ichor, Ascended, Elixir, Golden,
-- Godlike, KillsAllTime) and the full profile is pushed to its owner over `ProfileSync`.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Profile = require(ReplicatedStorage.Shared.Profile)
local Wilds = require(ReplicatedStorage.Shared.Wilds)
local Analytics = require("../Lib/Analytics")
local Net = require("../Lib/Net")

type Data = Profile.Data
type Record = { data: any, lock: { server: string, time: number }? }

local DataService = {}

local STORE_NAME = if RunService:IsStudio() then "HiganSoul_Studio_v1" else "HiganSoul_v1"
local AUTOSAVE = 150
local LOCK_EXPIRY = 600
local SERVER_ID = if RunService:IsStudio() then "studio-" .. HttpService:GenerateGUID(false) else game.JobId

local store: DataStore? = nil
local memoryMode = false
local probed = false
local sessions: { [Player]: Data } = {}
-- Souls whose load failed while the store was up: they play on fresh data that must never be saved
-- (it would overwrite the real record), and the Shop refuses their receipts.
local unsaved: { [Player]: boolean } = {}
local fresh: { [Player]: boolean } = {} -- first session ever (no saved record): analytics' funnel start
local loadedListeners: { (Player, Data) -> () } = {}
local changedListeners: { (Player, Data) -> () } = {}
local readyEvents: { [Player]: BindableEvent } = {}

local function withRetries<T>(label: string, attempts: number, fn: () -> T): (boolean, T?)
	local waitTime = 1
	for attempt = 1, attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(`[Data] {label} failed (attempt {attempt}): {result}`)
		if attempt < attempts then
			task.wait(waitTime + math.random())
			waitTime = math.min(waitTime * 2, 16)
		end
	end
	return false, nil
end

local function keyFor(player: Player): string
	return `User_{player.UserId}`
end

-- Returns (data, ok). ok=false means the store failed; data=nil with ok=true means locked elsewhere.
local function load(player: Player): (Data?, boolean)
	local s = store
	if not s then
		return Profile.default(), true
	end
	local loaded: Data? = nil
	local isNew = false
	local ok = withRetries("load", 4, function()
		s:UpdateAsync(keyFor(player), function(record: Record?): Record?
			local now = os.time()
			local current: Record = record or { data = nil, lock = nil }
			local lock = current.lock
			if lock and lock.server ~= SERVER_ID and now - lock.time < LOCK_EXPIRY then
				loaded = nil
				return nil
			end
			local data = Profile.migrate(current.data)
			loaded = data
			isNew = current.data == nil
			return { data = data, lock = { server = SERVER_ID, time = now } }
		end)
		return true
	end)
	if isNew and loaded then
		fresh[player] = true
	end
	return loaded, ok
end

-- Returns whether the profile reached the store.
local function save(player: Player, release: boolean): boolean
	local data = sessions[player]
	local s = store
	if not data or not s or memoryMode or unsaved[player] then
		return false
	end
	local written = false
	local ok = withRetries("save", 5, function()
		written = false
		s:UpdateAsync(keyFor(player), function(record: Record?): (Record?, { number }?)
			if record and record.lock and record.lock.server ~= SERVER_ID then
				return nil, nil -- the lock moved: never overwrite another server's session
			end
			-- A background save (autosave, purchase, Rift launch) that lands after the leave-save
			-- released the lock must not take it back: the player's next server would see a lock
			-- with no session behind it and kick them for up to LOCK_EXPIRY.
			if not release and not (record and record.lock) then
				return nil, nil
			end
			written = true
			return { data = data, lock = if release then nil else { server = SERVER_ID, time = os.time() } }, {
				player.UserId,
			}
		end)
		return true
	end)
	return ok and written
end

-- Drop our lock without writing data (the player left before their session started).
local function releaseLock(player: Player)
	local s = store
	if not s or memoryMode then
		return
	end
	withRetries("release", 3, function()
		s:UpdateAsync(keyFor(player), function(record: Record?): Record?
			if not record or not record.lock or record.lock.server ~= SERVER_ID then
				return nil
			end
			return { data = record.data, lock = nil }
		end)
		return true
	end)
end

local function mirror(player: Player, data: Data)
	player:SetAttribute("SoulPoints", data.soulPoints)
	player:SetAttribute("Ichor", data.ichor)
	player:SetAttribute("Ascended", data.ascended)
	player:SetAttribute("Elixir", Profile.elixirCount(data, Wilds.GODS))
	player:SetAttribute("Golden", data.golden)
	player:SetAttribute("Godlike", Profile.isGodlike(data, os.time()))
	player:SetAttribute("KillsAllTime", data.killsAllTime)
	player:SetAttribute("Energy", data.energy)
	player:SetAttribute("WeaponType", data.weapon)
end

local function sync(player: Player, data: Data)
	Net.ProfileSync:FireClient(player, {
		energy = data.energy,
		weapon = data.weapon,
		gear = data.gear,
		soulPoints = data.soulPoints,
		ichor = data.ichor,
		elixir = data.elixir,
		ascended = data.ascended,
		killsAllTime = data.killsAllTime,
		bestRound = data.bestRound,
		provingMarks = data.provingMarks,
		golden = data.golden,
		godlikeUntil = data.godlikeUntil,
		riftsWon = data.riftsWon,
		memory = memoryMode or unsaved[player] == true,
	})
end

local function onPlayerAdded(player: Player)
	local data: Data? = nil
	local ok = true
	for _ = 1, 3 do -- a server we just left may still be releasing the lock
		data, ok = load(player)
		if data or not ok or player.Parent ~= Players then
			break
		end
		task.wait(5)
	end
	if player.Parent ~= Players then
		if data then
			releaseLock(player) -- we took the lock for a player who is gone: free it for their next server
		end
		return
	end
	if not ok then
		warn("[Data] load failed: this soul plays unsaved this session (its saved record is left untouched)")
		unsaved[player] = true
		data = Profile.default()
	elseif not data then
		player:Kick("Your soul is still held by another server. Rejoin in a moment.")
		return
	end
	local loaded = data :: Data
	sessions[player] = loaded
	if fresh[player] then
		Analytics.path(player, Analytics.PATH.Crossed, "Crossed")
	end
	mirror(player, loaded)
	sync(player, loaded)
	local ready = readyEvents[player]
	if ready then
		ready:Fire()
	end
	for _, listener in loadedListeners do
		task.spawn(listener, player, loaded)
	end
end

---------------------------------------------------------------------------------------------------
-- API

function DataService.get(player: Player): Data?
	return sessions[player]
end

-- Yields until the player's profile is loaded (or they leave). nil if they left.
function DataService.waitFor(player: Player, timeout: number?): Data?
	local data = sessions[player]
	if data then
		return data
	end
	local event = readyEvents[player]
	if not event then
		event = Instance.new("BindableEvent")
		readyEvents[player] = event
	end
	local deadline = os.clock() + (timeout or 30)
	while not sessions[player] and player.Parent == Players and os.clock() < deadline do
		task.wait(0.1)
	end
	return sessions[player]
end

-- Mutate a profile in place and push the change. `fn` must not yield.
function DataService.update(player: Player, fn: (Data) -> ()): boolean
	local data = sessions[player]
	if not data then
		return false
	end
	fn(data)
	mirror(player, data)
	sync(player, data)
	for _, listener in changedListeners do
		task.spawn(listener, player, data)
	end
	return true
end

-- Save now (purchases, the GOLDEN achievement). Yields. Returns whether the save reached the store.
function DataService.flush(player: Player): boolean
	return save(player, false)
end

function DataService.isMemoryMode(): boolean
	return memoryMode
end

-- Whether this is the soul's first session ever (nothing was saved for them before).
function DataService.isNew(player: Player): boolean
	return fresh[player] == true
end

-- Whether this player's progress is being persisted (false in MEMORY mode or after a failed load).
function DataService.isPersistent(player: Player): boolean
	return store ~= nil and not memoryMode and not unsaved[player]
end

-- Yields until the start-up DataStore probe has decided between cloud and MEMORY mode.
function DataService.waitReady()
	while not probed do
		task.wait(0.1)
	end
end

function DataService.onLoaded(listener: (Player, Data) -> ())
	table.insert(loadedListeners, listener)
	for player, data in sessions do
		task.spawn(listener, player, data)
	end
end

function DataService.onChanged(listener: (Player, Data) -> ())
	table.insert(changedListeners, listener)
end

function DataService.resync(player: Player)
	local data = sessions[player]
	if data then
		sync(player, data)
	end
end

---------------------------------------------------------------------------------------------------

function DataService.init(_self: any)
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		memoryMode = true
		warn(`[Data] no DataStore ({result}); running in MEMORY mode`)
	end
end

function DataService.start(_self: any)
	-- Probe once: a Studio place without API access fails every call; switch to memory mode fast.
	local s = store
	if s then
		local probeOk, probeErr = pcall(function()
			s:GetAsync("probe")
		end)
		if not probeOk then
			memoryMode = true
			store = nil
			warn(`[Data] DataStore probe failed ({probeErr}); running in MEMORY mode, nothing is saved`)
		end
	end
	probed = true

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player, true)
		sessions[player] = nil
		unsaved[player] = nil
		fresh[player] = nil
		local event = readyEvents[player]
		if event then
			event:Destroy()
			readyEvents[player] = nil
		end
	end)

	task.spawn(function()
		task.wait(math.random() * AUTOSAVE)
		while true do
			for player in sessions do
				task.spawn(save, player, false)
			end
			task.wait(AUTOSAVE)
		end
	end)

	game:BindToClose(function()
		if RunService:IsStudio() then
			task.wait(1)
		end
		local pending = 0
		for player in sessions do
			pending += 1
			task.spawn(function()
				save(player, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait()
		end
	end)
end

return DataService
