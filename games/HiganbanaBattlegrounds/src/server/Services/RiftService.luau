--!strict
-- The Rift: Yomi, the hidden dimension, and the Master God.
--
-- On a normal server: the Elixir Shrine stands on the Ferry Landing. A soul holding all six pieces
-- of the Elixir of Life combines them there, which reserves a private server (the Rift) and opens a
-- party: they invite souls in this server, or online friends in other servers (MessagingService),
-- up to RIFT_PARTY. Launching consumes the six pieces and carries the party to the Rift.
--
-- On a Rift server (any reserved server of this place): Yomi is raised far from the Far Shore, the
-- party lands on it, and after a short gathering Yomotsu, Mother of the Dead, wakes. Friendly fire
-- is ON there (the Rift zone is open battle). The soul whose blow fells her wins the GOLDEN
-- achievement and an animated GODLIKE name for 30 days; everyone who shared the fight is paid.
-- Then the Rift closes and carries everyone home.
--
-- Studio cannot teleport, so there the same fight runs in place: launching moves the party to Yomi
-- inside this server (`Debug:Invoke("rift")` does the same without the pieces).

local BadgeService = game:GetService("BadgeService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local FarShore = require(ReplicatedStorage.Shared.FarShore)
local Products = require(ReplicatedStorage.Shared.Products)
local Profile = require(ReplicatedStorage.Shared.Profile)
local Wilds = require(ReplicatedStorage.Shared.Wilds)
local Analytics = require("../Lib/Analytics")
local Net = require("../Lib/Net")
local CombatService = require("./CombatService")
local DataService = require("./DataService")
local LeaderboardService = require("./LeaderboardService")
local Registry = require("./Registry")
local StatsService = require("./StatsService")
local WildsService = require("./WildsService")

type Entity = Registry.Entity

local RiftService = {}

local RIFT_PARTY = 8
local GATHER_SECONDS = 20 -- the party gathers on Yomi before she wakes
local FIGHT_SECONDS = 360
local HOME_DELAY = 25 -- seconds after the end before the Rift carries everyone home
local HEALTH_BASE = 6000
local HEALTH_PER_SOUL = 3000
local GODLIKE_DAYS = 30
local SHRINE_AT = { -30, 50, 160 }
local INVITE_TOPIC = "HiganRiftInvite"
local GODLIKE_TOPIC = "HiganGodlike"

local GOLD = Color3.fromRGB(255, 205, 120)
local YOMI = Color3.fromRGB(150, 90, 220)
local UP = Vector3.new(0, 1, 0)

type Party = {
	summoner: Player,
	code: string?, -- the reserved server's access code (nil in Studio)
	invited: { [number]: boolean }, -- userIds
	accepted: { [Player]: boolean },
	launched: boolean,
}

local parties: { [Player]: Party } = {} -- by summoner
-- Rift crossings in flight, by player: a failed crossing is retried, and a summoner who never
-- arrives gets their six pieces back.
type Crossing = { code: string, summoner: boolean, tries: number, refunded: boolean }
local crossings: { [Player]: Crossing } = {}
local farInvites: { [Player]: { [string]: boolean } } = {} -- access codes this player was invited with
local localConnections: { RBXScriptConnection } = {}
local TELEPORT_TRIES = 3
local isRiftServer = false
local riftBuilt: Folder? = nil
type FightState = "idle" | "gathering" | "fighting" | "over"
type Fight = {
	state: FightState,
	boss: Entity?,
	endsAt: number,
	wakeAt: number,
	members: { [Player]: boolean },
}
local fight: Fight = {
	state = "idle",
	boss = nil,
	endsAt = 0,
	wakeAt = 0,
	members = {},
}

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function fightLive(): boolean
	local state: FightState = fight.state
	return state == "gathering" or state == "fighting"
end

local function fire(target: Player?, event: string, data: any)
	if target then
		Net.RiftFx:FireClient(target, event, data)
	else
		Net.RiftFx:FireAllClients(event, data)
	end
end

---------------------------------------------------------------------------------------------------
-- Yomi, built from parts (the Rift has no saved map)

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Slate
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

local function buildYomi(): Folder
	local existing = riftBuilt
	if existing and existing.Parent then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Yomi"
	local region = Wilds.RIFT
	local cx, cz = region.center[1], region.center[2]
	local y = region.ground
	-- the floor: a wide disc of dark slate ringed with violet light
	part(folder, {
		Name = "Floor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, region.radius * 2, region.radius * 2),
		CFrame = CFrame.new(cx, y - 2, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(38, 32, 44),
	})
	part(folder, {
		Name = "Rim",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, region.radius * 2 + 2, region.radius * 2 + 2),
		CFrame = CFrame.new(cx, y - 3.6, cz) * CFrame.Angles(0, 0, math.rad(90)),
		Color = YOMI,
		Material = Enum.Material.Neon,
	})
	-- eight broken pillars and a black torii at the gate
	for index = 0, 7 do
		local angle = index / 8 * math.pi * 2
		local radius = region.radius - 8
		local height = 18 + (index % 3) * 9
		local pillar = part(folder, {
			Name = "Pillar",
			Size = Vector3.new(5, height, 5),
			CFrame = CFrame.new(cx + math.cos(angle) * radius, y + height / 2, cz + math.sin(angle) * radius)
				* CFrame.Angles(0, angle, math.rad((index % 2) * 6 - 3)),
			Color = Color3.fromRGB(58, 50, 62),
		})
		local light = Instance.new("PointLight")
		light.Color = YOMI
		light.Range = 22
		light.Brightness = 1.6
		light.Parent = pillar
	end
	local gx, gz = region.bridgeTo[1], region.bridgeTo[2]
	for _, side in { -1, 1 } do
		part(folder, {
			Name = "ToriiPost",
			Size = Vector3.new(2, 20, 2),
			CFrame = CFrame.new(gx + side * 9, y + 10, gz),
			Color = Color3.fromRGB(20, 16, 22),
			Material = Enum.Material.Wood,
		})
	end
	part(folder, {
		Name = "ToriiBeam",
		Size = Vector3.new(26, 2, 2.4),
		CFrame = CFrame.new(gx, y + 20, gz),
		Color = Color3.fromRGB(20, 16, 22),
		Material = Enum.Material.Wood,
	})
	folder.Parent = Workspace
	riftBuilt = folder
	return folder
end

local function landingSpot(index: number): Vector3
	local region = Wilds.RIFT
	local angle = (index % 8) / 8 * math.pi * 2
	return Vector3.new(
		region.bridgeTo[1] + math.cos(angle) * 6,
		region.ground + 4,
		region.bridgeTo[2] + 10 + math.sin(angle) * 6
	)
end

local function sendToYomi(player: Player, index: number)
	-- the character registers once its profile and loadout are applied (FighterService)
	local entity = Registry.forPlayer(player)
	local deadline = os.clock() + 12
	while (not entity or not Registry.isAlive(entity)) and os.clock() < deadline and player.Parent == Players do
		task.wait(0.2)
		entity = Registry.forPlayer(player)
	end
	if entity and Registry.isAlive(entity) then
		CombatService.teleport(entity, CFrame.new(landingSpot(index)))
	end
end

local function sendHomeLocal(player: Player)
	local entity = Registry.forPlayer(player)
	local spawn = FarShore.SPAWNS[1]
	if entity and Registry.isAlive(entity) then
		CombatService.teleport(entity, CFrame.new(spawn[1], spawn[2] + 4, spawn[3]))
	end
end

---------------------------------------------------------------------------------------------------
-- The fight (Rift server, or in place in Studio)

local function members(): { Player }
	local list = {}
	for player in fight.members do
		if player.Parent == Players then
			table.insert(list, player)
		end
	end
	return list
end

-- Rift server: carry souls back to a public Far Shore server, retrying; a soul the ferry cannot
-- carry is released with a message instead of being stranded in an empty Rift.
local function teleportHome(list: { Player })
	local pending = list
	for attempt = 1, TELEPORT_TRIES do
		local still = {}
		for _, player in pending do
			if player.Parent == Players then
				table.insert(still, player)
			end
		end
		if #still == 0 then
			return
		end
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, still)
		end)
		if ok then
			return
		end
		warn(`[Rift] teleport home failed (attempt {attempt}): {err}`)
		pending = still
		task.wait(2 * attempt)
	end
	for _, player in pending do
		if player.Parent == Players then
			player:Kick("The Rift has closed. Rejoin Higanbana Battlegrounds to return to the Far Shore.")
		end
	end
end

local function closeRift(message: string)
	fight.state = "over"
	fire(nil, "over", { message = message, home = HOME_DELAY })
	task.delay(HOME_DELAY, function()
		local list = members()
		if isRiftServer then
			teleportHome(Players:GetPlayers())
		else
			for _, player in list do
				sendHomeLocal(player)
			end
			WildsService.despawn(Wilds.MASTER_GOD)
			table.clear(fight.members)
			for _, connection in localConnections do
				connection:Disconnect()
			end
			table.clear(localConnections)
			fight.state = "idle"
			fight.boss = nil
		end
	end)
end

local function crownGodlike(player: Player)
	local untilTime = os.time() + GODLIKE_DAYS * 86400
	DataService.update(player, function(d)
		d.golden = true
		d.godlikeUntil = untilTime
		d.riftsWon += 1
	end)
	task.spawn(DataService.flush, player)
	task.spawn(LeaderboardService.addGodlike, player.UserId, player.DisplayName, untilTime)
	Analytics.path(player, Analytics.PATH.Godlike, "Godlike")
	if Products.GOLDEN_BADGE_ID ~= 0 then
		task.spawn(pcall, function()
			BadgeService:AwardBadge(player.UserId, Products.GOLDEN_BADGE_ID)
		end)
	end
	if not RunService:IsStudio() then
		task.spawn(pcall, function()
			MessagingService:PublishAsync(GODLIKE_TOPIC, { u = player.UserId, n = player.DisplayName, t = untilTime })
		end)
	end
end

local function onDefeat(defeat: WildsService.Defeat)
	if defeat.spec.id ~= Wilds.MASTER_GOD or fight.state ~= "fighting" then
		return
	end
	local killer = defeat.killer
	if killer then
		crownGodlike(killer)
		StatsService.announce(`{killer.DisplayName} struck the final blow on Yomotsu and is GODLIKE!`, GOLD)
		fire(nil, "golden", { name = killer.DisplayName, userId = killer.UserId })
		closeRift(`{killer.DisplayName} is GODLIKE. The Rift is closing.`)
	else
		closeRift("Yomotsu fell, but no soul's blow was the last. The Rift is closing.")
	end
end

local function wake()
	local count = math.max(1, #members())
	fight.state = "fighting"
	fight.endsAt = now() + FIGHT_SECONDS
	fight.boss = WildsService.spawnBoss(Wilds.MASTER_GOD, Wilds.RIFT, HEALTH_BASE + HEALTH_PER_SOUL * count)
	StatsService.announce("Yomotsu, Mother of the Dead, wakes. The last blow takes everything.", YOMI)
	fire(nil, "wake", { endsAt = fight.endsAt })
	task.delay(FIGHT_SECONDS, function()
		if fight.state == "fighting" then
			WildsService.despawn(Wilds.MASTER_GOD)
			closeRift("Yomotsu sinks back into Yomi. The Elixir is spent.")
		end
	end)
end

local function beginGathering()
	if fight.state ~= "idle" then
		return
	end
	buildYomi()
	fight.state = "gathering"
	local wakeAt = now() + GATHER_SECONDS
	fight.wakeAt = wakeAt
	fire(nil, "gather", { wakeAt = wakeAt })
	task.delay(GATHER_SECONDS, wake)
end

-- Studio / debug: run the fight here with `list` (Studio cannot teleport).
function RiftService.localRift(list: { Player })
	if fight.state ~= "idle" then
		return false
	end
	buildYomi()
	for index, player in list do
		fight.members[player] = true
		task.spawn(sendToYomi, player, index)
		table.insert(
			localConnections,
			player.CharacterAdded:Connect(function()
				-- a soul that falls in Yomi rises in Yomi while the fight lasts
				if fight.members[player] and fightLive() then
					task.spawn(sendToYomi, player, index)
				end
			end)
		)
	end
	beginGathering()
	return true
end

function RiftService.debugSnapshot(): { [string]: any }
	local boss = fight.boss
	return {
		rift = isRiftServer,
		state = fight.state,
		members = #members(),
		boss = if boss then math.floor(boss.humanoid.Health) else nil,
		parties = (function()
			local n = 0
			for _ in parties do
				n += 1
			end
			return n
		end)(),
	}
end

---------------------------------------------------------------------------------------------------
-- The shrine and the party (normal servers)

local function hasAllPieces(player: Player): boolean
	local data = DataService.get(player)
	return data ~= nil and Profile.elixirCount(data, Wilds.GODS) >= #Wilds.GODS
end

local function partyView(party: Party): { [string]: any }
	local accepted = {}
	for player in party.accepted do
		table.insert(accepted, { userId = player.UserId, name = player.DisplayName })
	end
	local invited = {}
	for userId in party.invited do
		table.insert(invited, userId)
	end
	local nearby = {}
	for _, other in Players:GetPlayers() do
		if other ~= party.summoner then
			table.insert(nearby, { userId = other.UserId, name = other.DisplayName })
		end
	end
	return {
		summoner = party.summoner.DisplayName,
		accepted = accepted,
		invited = invited,
		nearby = nearby,
		max = RIFT_PARTY,
	}
end

local function partySize(party: Party): number
	local count = 1
	for player in party.accepted do
		if player.Parent == Players then
			count += 1
		end
	end
	return count
end

local function combine(player: Player)
	if isRiftServer then
		return
	end
	if parties[player] then
		fire(player, "party", partyView(parties[player]))
		return
	end
	if not hasAllPieces(player) then
		local data = DataService.get(player)
		local count = if data then Profile.elixirCount(data, Wilds.GODS) else 0
		StatsService.toast(player, `The shrine needs all six pieces of the Elixir of Life ({count}/6).`)
		return
	end
	local party: Party = { summoner = player, code = nil, invited = {}, accepted = {}, launched = false }
	parties[player] = party
	if not RunService:IsStudio() then
		local ok, code = pcall(function()
			local reserved = TeleportService:ReserveServer(game.PlaceId)
			return reserved
		end)
		if ok and type(code) == "string" then
			party.code = code
		else
			warn(`[Rift] could not reserve a server: {code}`)
			parties[player] = nil
			StatsService.toast(player, "The Rift would not open. Try again in a moment.")
			return
		end
	end
	StatsService.announce(`{player.DisplayName} combined the Elixir of Life. A Rift to Yomi is opening...`, YOMI)
	fire(player, "party", partyView(party))
end

local function invite(player: Player, userId: unknown)
	local party = parties[player]
	if not party or party.launched or type(userId) ~= "number" then
		return
	end
	if partySize(party) >= RIFT_PARTY then
		StatsService.toast(player, `A Rift party holds {RIFT_PARTY} souls.`)
		return
	end
	party.invited[userId] = true
	local target = Players:GetPlayerByUserId(userId)
	if target then
		fire(target, "invite", { from = player.DisplayName, fromUserId = player.UserId })
		StatsService.toast(player, `Invited {target.DisplayName}.`)
	elseif party.code and not RunService:IsStudio() then
		-- a friend in another server: only real friends may be pulled across servers
		local okFriend, isFriend = pcall(function()
			return player:IsFriendsWithAsync(userId)
		end)
		if not okFriend or not isFriend then
			return
		end
		pcall(function()
			MessagingService:PublishAsync(INVITE_TOPIC, { to = userId, from = player.DisplayName, code = party.code })
		end)
		StatsService.toast(player, "Invite sent across the mist.")
	end
	fire(player, "party", partyView(party))
end

local function accept(player: Player, fromUserId: unknown)
	if type(fromUserId) ~= "number" then
		return
	end
	local summoner = Players:GetPlayerByUserId(fromUserId)
	local party = if summoner then parties[summoner] else nil
	if not party or party.launched or not party.invited[player.UserId] then
		return
	end
	if partySize(party) >= RIFT_PARTY then
		StatsService.toast(player, "That Rift party is full.")
		return
	end
	party.accepted[player] = true
	StatsService.toast(party.summoner, `{player.DisplayName} will follow you into Yomi.`)
	fire(party.summoner, "party", partyView(party))
	fire(player, "joined", { summoner = party.summoner.DisplayName })
end

local function riftOptions(code: string, summoner: number?): TeleportOptions
	local options = Instance.new("TeleportOptions")
	local reserved: any = options
	reserved.ReservedServerAccessCode = code
	options:SetTeleportData({ mode = "Rift", summoner = summoner })
	return options
end

local function refundPieces(player: Player, crossing: Crossing)
	if crossing.refunded then
		return
	end
	crossing.refunded = true
	DataService.update(player, function(d)
		for _, god in Wilds.GODS do
			d.elixir[god] = true
		end
	end)
	task.spawn(DataService.flush, player)
	StatsService.toast(player, "The Rift collapsed before you crossed. Your six pieces are returned.")
end

-- A crossing failed (TeleportAsync threw, or TeleportInitFailed): retry, then give up gracefully.
local function crossingFailed(player: Player)
	local crossing = crossings[player]
	if not crossing or player.Parent ~= Players then
		return
	end
	if crossing.tries >= TELEPORT_TRIES then
		crossings[player] = nil
		if crossing.summoner then
			refundPieces(player, crossing)
		else
			StatsService.toast(player, "The Rift would not take you. The others crossed without you.")
		end
		return
	end
	crossing.tries += 1
	task.delay(2 * crossing.tries, function()
		if crossings[player] ~= crossing or player.Parent ~= Players then
			return
		end
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, { player }, riftOptions(crossing.code, nil))
		end)
		if not ok then
			warn(`[Rift] teleport retry failed: {err}`)
			crossingFailed(player)
		end
	end)
end

local function launch(player: Player)
	local party = parties[player]
	if not party or party.launched then
		return
	end
	if not hasAllPieces(player) then
		parties[player] = nil
		return
	end
	party.launched = true
	DataService.update(player, function(d)
		for _, god in Wilds.GODS do
			d.elixir[god] = nil
		end
	end)
	task.spawn(DataService.flush, player)
	local list = { player }
	for member in party.accepted do
		if member.Parent == Players then
			table.insert(list, member)
		end
	end
	StatsService.announce(`{player.DisplayName} and {#list - 1} other soul(s) crossed into Yomi.`, YOMI)
	for _, member in list do
		Analytics.path(member, Analytics.PATH.EnteredRift, "EnteredRift")
	end
	fire(nil, "launched", { summoner = player.DisplayName })
	parties[player] = nil
	if RunService:IsStudio() or not party.code then
		RiftService.localRift(list)
		return
	end
	local code = party.code :: string
	for _, member in list do
		crossings[member] = { code = code, summoner = member == player, tries = 1, refunded = false }
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(game.PlaceId, list, riftOptions(code, player.UserId))
	end)
	if not ok then
		warn(`[Rift] teleport failed: {err}`)
		for _, member in list do
			crossingFailed(member)
		end
	end
end

local function buildShrine()
	if isRiftServer then
		return
	end
	local hit = Registry.raycastWorld(Vector3.new(SHRINE_AT[1], 300, SHRINE_AT[3]), Vector3.new(0, -400, 0))
	local base = if hit then hit.Position else Vector3.new(SHRINE_AT[1], SHRINE_AT[2], SHRINE_AT[3])
	local model = Instance.new("Model")
	model.Name = "ElixirShrine"
	part(model, {
		Name = "Plinth",
		Size = Vector3.new(6, 1.2, 6),
		CFrame = CFrame.new(base + UP * 0.6),
		Color = Color3.fromRGB(46, 40, 50),
	})
	part(model, {
		Name = "Pillar",
		Size = Vector3.new(2.2, 4, 2.2),
		CFrame = CFrame.new(base + UP * 3.2),
		Color = Color3.fromRGB(70, 60, 74),
	})
	local bowl = part(model, {
		Name = "Bowl",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.8, 4, 4),
		CFrame = CFrame.new(base + UP * 5.6) * CFrame.Angles(0, 0, math.rad(90)),
		Color = GOLD,
		Material = Enum.Material.Metal,
	})
	local flame = part(model, {
		Name = "Flame",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.6, 1.6, 1.6),
		CFrame = CFrame.new(base + UP * 6.8),
		Color = YOMI,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Color = YOMI
	light.Range = 16
	light.Brightness = 2
	light.Parent = flame
	for index = 0, 5 do
		local angle = index / 6 * math.pi * 2
		local gem = part(model, {
			Name = `Piece_{Wilds.GODS[index + 1]}`,
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.7, 0.7, 0.7),
			CFrame = CFrame.new(base + UP * 6.2 + Vector3.new(math.cos(angle) * 1.6, 0, math.sin(angle) * 1.6)),
			Color = Color3.fromRGB(90, 80, 96),
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		gem:SetAttribute("God", Wilds.GODS[index + 1])
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Combine the Elixir of Life"
	prompt.ObjectText = "Elixir Shrine"
	prompt.HoldDuration = 1.2
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = bowl
	prompt.Triggered:Connect(combine)
	model.Parent = Workspace
end

---------------------------------------------------------------------------------------------------

function RiftService.init(_self: any)
	isRiftServer = game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
	Workspace:SetAttribute("RiftServer", isRiftServer)
	WildsService.onBossDefeated(onDefeat)
end

function RiftService.start(_self: any)
	Net.Request.OnServerEvent:Connect(function(player, action, a)
		if action ~= "riftCombine" and action ~= "riftInvite" and action ~= "riftAccept" and action ~= "riftLaunch" then
			return
		end
		if not Net.allowRequest(player, 2) then
			return
		end
		if action == "riftCombine" then
			combine(player)
		elseif action == "riftInvite" then
			invite(player, a)
		elseif action == "riftAccept" then
			accept(player, a)
		else
			launch(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		parties[player] = nil
		crossings[player] = nil -- leaving mid-crossing means the teleport carried them
		farInvites[player] = nil
		fight.members[player] = nil
		for _, party in parties do
			party.accepted[player] = nil
		end
	end)

	if isRiftServer then
		buildYomi()
		local index = 0
		local function arrive(player: Player)
			-- a Rift that is over, or already holds a full party, sends late souls straight home
			if fight.state == "over" or #members() >= RIFT_PARTY then
				fire(player, "over", { message = "This Rift is closed or full. The ferry carries you home.", home = 3 })
				task.delay(3, teleportHome, { player })
				return
			end
			index += 1
			local slot = index
			fight.members[player] = true
			player.CharacterAdded:Connect(function()
				task.wait(0.5)
				local state: FightState = fight.state -- re-read: it changes while we wait
				if state ~= "over" then
					sendToYomi(player, slot)
				end
			end)
			if player.Character then
				task.delay(1, sendToYomi, player, slot)
			end
			if fight.state == "idle" then
				beginGathering()
			else
				fire(player, "gather", { wakeAt = fight.wakeAt, endsAt = fight.endsAt })
			end
		end
		local homeTries: { [Player]: number } = {}
		TeleportService.TeleportInitFailed:Connect(function(player, result, message)
			warn(`[Rift] teleport home failed for {player.Name}: {result.Name} {message}`)
			local tries = (homeTries[player] or 0) + 1
			homeTries[player] = tries
			if tries < TELEPORT_TRIES then
				task.delay(2 * tries, teleportHome, { player })
			elseif player.Parent == Players then
				player:Kick("The Rift has closed. Rejoin Higanbana Battlegrounds to return to the Far Shore.")
			end
		end)
		Players.PlayerRemoving:Connect(function(player)
			homeTries[player] = nil
		end)
		Players.PlayerAdded:Connect(arrive)
		for _, player in Players:GetPlayers() do
			task.spawn(arrive, player)
		end
		return
	end

	buildShrine()
	if not RunService:IsStudio() then
		pcall(function()
			MessagingService:SubscribeAsync(INVITE_TOPIC, function(message)
				local data = message.Data
				if type(data) ~= "table" or type(data.to) ~= "number" or type(data.code) ~= "string" then
					return
				end
				local target = Players:GetPlayerByUserId(data.to)
				if target and #data.code <= 128 then
					local codes = farInvites[target] or {}
					farInvites[target] = codes
					codes[data.code] = true
					fire(target, "farInvite", { from = string.sub(tostring(data.from), 1, 40), code = data.code })
				end
			end)
		end)
		pcall(function()
			MessagingService:SubscribeAsync(GODLIKE_TOPIC, function(message)
				local data = message.Data
				if type(data) == "table" and type(data.u) == "number" and type(data.t) == "number" then
					task.spawn(LeaderboardService.addGodlike, data.u, tostring(data.n), data.t, false)
					StatsService.announce(`{tostring(data.n)} felled the Master God and is GODLIKE!`, GOLD)
				end
			end)
		end)
		-- a friend's invite from another server: accept by joining their reserved Rift directly
		Net.Request.OnServerEvent:Connect(function(player, action, code)
			if action ~= "riftJoinFar" or type(code) ~= "string" or #code > 128 then
				return
			end
			if not Net.allowRequest(player, 5) then
				return
			end
			-- only a code this server actually relayed to this player: no joining arbitrary reserved servers
			local codes = farInvites[player]
			if not codes or not codes[code] then
				return
			end
			codes[code] = nil
			crossings[player] = { code = code, summoner = false, tries = 1, refunded = false }
			local ok, err = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player }, riftOptions(code, nil))
			end)
			if not ok then
				warn(`[Rift] far join failed: {err}`)
				crossingFailed(player)
			end
		end)
		TeleportService.TeleportInitFailed:Connect(function(player, result, message)
			if crossings[player] then
				warn(`[Rift] crossing failed for {player.Name}: {result.Name} {message}`)
				crossingFailed(player)
			end
		end)
	end
end

return RiftService
