--!strict
-- Ranked rounds on the Far Shore. The world clock cuts time into 2-minute slots (Rounds.luau): kills
-- made on the Far Shore during a slot's fight phase count for that round. When the fight phase
-- ends the podium is shown, each soul's round kills are added to today's cross-server board, and
-- every soul in this server who stands in today's Top 50 Ascends: the six god islands open to
-- them for good. Kills in the Wilds or the Rift never count for rounds; every soul-kill counts for
-- the All-Time board.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Rounds = require(ReplicatedStorage.Shared.Rounds)
local Wilds = require(ReplicatedStorage.Shared.Wilds)
local Analytics = require("../Lib/Analytics")
local Net = require("../Lib/Net")
local DataService = require("./DataService")
local LeaderboardService = require("./LeaderboardService")
local Registry = require("./Registry")
local StatsService = require("./StatsService")

type Entity = Registry.Entity
type Entry = Rounds.Entry

local RoundService = {}

local GOLD = Color3.fromRGB(255, 205, 120)

local roundId = -1
local finished = -1
local kills: { [Player]: number } = {}
local killPairs: { [string]: number } = {} -- killer:victim counts this round (Rounds.creditKill)

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function onFarShore(entity: Entity): boolean
	local position = entity.root.Position
	return Wilds.regionAt(position.X, position.Z) == nil and Workspace:GetAttribute("RiftServer") ~= true
end

local function entries(): { Entry }
	local list: { Entry } = {}
	for player, count in kills do
		if player.Parent == Players and count > 0 then
			table.insert(list, { userId = player.UserId, name = player.DisplayName, score = count })
		end
	end
	return Rounds.rank(list, Rounds.TOP_N)
end

local function publishRound()
	local ranked = entries()
	LeaderboardService.setRound(ranked)
	Net.Boards:FireAllClients("round", { round = ranked, roundId = roundId })
end

local function ascend(player: Player, reason: string)
	local data = DataService.get(player)
	if not data or data.ascended then
		return
	end
	DataService.update(player, function(d)
		d.ascended = true
	end)
	StatsService.announce(`{player.DisplayName} has ASCENDED ({reason}). The god islands are open to them.`, GOLD)
	StatsService.toast(player, "You are Ascended! Walk any bridge to a god island.")
	Analytics.path(player, Analytics.PATH.Ascended, "Ascended")
	task.spawn(DataService.flush, player)
end

local function finishRound(id: number)
	if finished == id then
		return
	end
	finished = id
	local ranked = entries()
	LeaderboardService.setRound(ranked)
	local podium = {}
	for index = 1, math.min(Rounds.PODIUM, #ranked) do
		podium[index] = ranked[index]
	end
	Net.Boards:FireAllClients("results", { podium = podium, roundId = id, endsAt = Rounds.startOf(id + 1) })
	if podium[1] then
		StatsService.announce(`Round over: {podium[1].name} takes the round with {podium[1].score} kills!`, GOLD)
	else
		StatsService.announce("Round over: no soul fell this round.", GOLD)
	end
	-- the Proving: a clear round winner with enough kills earns a mark; enough marks Ascend
	local winner = podium[1]
	local champion = if winner then Players:GetPlayerByUserId(winner.userId) else nil
	if champion and Rounds.earnsMark(ranked, champion.UserId) then
		local marks = 0
		DataService.update(champion, function(d)
			if not d.ascended then
				d.provingMarks += 1
			end
			marks = d.provingMarks
		end)
		local data = DataService.get(champion)
		if data and not data.ascended then
			if marks >= Rounds.PROVING_MARKS then
				ascend(champion, `{Rounds.PROVING_MARKS} rounds won`)
			else
				StatsService.toast(
					champion,
					`Proving Mark {marks}/{Rounds.PROVING_MARKS}: win {Rounds.PROVING_MARKS - marks} more round(s) to Ascend.`
				)
			end
		end
	end
	-- a copy: addDaily yields on MemoryStore, and a new round clears `kills` meanwhile
	for player, count in table.clone(kills) do
		if count > 0 and player.Parent == Players then
			DataService.update(player, function(d)
				d.bestRound = math.max(d.bestRound, count)
			end)
			LeaderboardService.addDaily(player.UserId, player.DisplayName, count)
		end
	end
	local daily = LeaderboardService.refreshDaily()
	for _, player in Players:GetPlayers() do
		if Rounds.ascendsDaily(daily, player.UserId) then
			ascend(player, "today's Top 50")
		end
	end
	LeaderboardService.broadcast()
end

local function startRound(id: number, announce: boolean)
	roundId = id
	table.clear(kills)
	table.clear(killPairs)
	publishRound()
	if announce then
		StatsService.announce(`A new round begins! Far Shore kills count for {Rounds.clock(Rounds.FIGHT)}.`, GOLD)
	end
end

local function onKill(killer: Player, victim: Player, killerEntity: Entity, _victimEntity: Entity)
	-- farming one soul (an alt, a friend trading kills) stops counting after a couple of kills a round
	if not Rounds.creditKill(killPairs, killer.UserId, victim.UserId) then
		return
	end
	local firstKill = false
	DataService.update(killer, function(d)
		d.killsAllTime += 1
		firstKill = d.killsAllTime == 1
	end)
	if firstKill then
		Analytics.path(killer, Analytics.PATH.FirstKill, "FirstKill")
	end
	if Workspace:GetAttribute("RiftServer") == true then
		return
	end
	if Rounds.phase(now()) ~= "fight" or not onFarShore(killerEntity) then
		return
	end
	kills[killer] = (kills[killer] or 0) + 1
	publishRound()
end

---------------------------------------------------------------------------------------------------
-- Debug hooks

-- End the current round's fight now (playtests).
function RoundService.forceFinish()
	finishRound(roundId)
end

function RoundService.addKills(player: Player, count: number)
	kills[player] = (kills[player] or 0) + count
	publishRound()
end

function RoundService.forceAscend(player: Player)
	ascend(player, "by decree")
end

function RoundService.snapshot(): { [string]: any }
	local t = now()
	return { roundId = roundId, phase = Rounds.phase(t), remaining = Rounds.remaining(t), round = entries() }
end

---------------------------------------------------------------------------------------------------

function RoundService.start(_self: any)
	StatsService.onKill(onKill)
	Players.PlayerRemoving:Connect(function(player)
		kills[player] = nil
	end)
	if Workspace:GetAttribute("RiftServer") == true then
		-- no rounds here, but the same-victim cap still needs a fresh window now and then
		while true do
			task.wait(Rounds.LENGTH)
			table.clear(killPairs)
		end
	end
	while true do
		local t = now()
		local id = Rounds.id(t)
		if id ~= roundId then
			if roundId >= 0 and finished ~= roundId then
				task.spawn(finishRound, roundId)
			end
			startRound(id, roundId >= 0)
		elseif Rounds.phase(t) == "results" and finished ~= id then
			task.spawn(finishRound, id)
		end
		task.wait(0.25)
	end
end

return RoundService
