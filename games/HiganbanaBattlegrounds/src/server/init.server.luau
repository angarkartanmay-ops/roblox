--!strict
-- Server entry point: require every service, run each `init` (sync, no yielding), then each `start`.
-- Also exposes a server-only `Debug` BindableFunction (ServerScriptService is never replicated, so
-- clients cannot reach it) that playtests use to drive the game from the Studio MCP.

-- Never run inside another game's place (see Shared/GameIdentity).
if not require(game:GetService("ReplicatedStorage").Shared.GameIdentity).check("server") then
	return
end

type Service = {
	init: ((self: Service) -> ())?,
	start: ((self: Service) -> ())?,
}

local servicesFolder = script:WaitForChild("Services")
local services: { [string]: Service } = {}

for _, module in servicesFolder:GetChildren() do
	if module:IsA("ModuleScript") then
		services[module.Name] = (require :: any)(module)
	end
end

-- Deterministic order: the map must exist before anything spawns into it, and combat before the
-- services that hook into it.
local ORDER = {
	"Registry",
	"DataService",
	"MapService",
	"StatusService",
	"KiService",
	"ProjectileService",
	"CombatService",
	"ThirstService",
	"StatsService",
	"FighterService",
	"DummyService",
	"ElderService",
	"WildsService",
	"LeaderboardService",
	"RoundService",
	"EconomyService",
	"ShopService",
	"RiftService",
}

local ordered: { string } = {}
local seen: { [string]: boolean } = {}
for _, name in ORDER do
	if services[name] then
		table.insert(ordered, name)
		seen[name] = true
	end
end
for name in services do
	if not seen[name] then
		table.insert(ordered, name)
	end
end

for _, name in ordered do
	local service = services[name]
	local init = service.init
	if init then
		debug.setmemorycategory(name)
		init(service)
		debug.resetmemorycategory()
	end
end

for _, name in ordered do
	local service = services[name]
	local start = service.start
	if start then
		task.spawn(function()
			debug.setmemorycategory(name)
			start(service)
		end)
	end
end

---------------------------------------------------------------------------------------------------
-- Debug hooks (server only)

local Players = game:GetService("Players")

local Registry = services.Registry :: any
local CombatService = services.CombatService :: any
local KiService = services.KiService :: any
local ThirstService = services.ThirstService :: any
local WildsService = services.WildsService :: any
local RoundService = services.RoundService :: any
local DataService = services.DataService :: any
local RiftService = services.RiftService :: any
local EconomyService = services.EconomyService :: any
local FighterService = services.FighterService :: any
local Wilds = require(game:GetService("ReplicatedStorage").Shared.Wilds)
local Gear = require(game:GetService("ReplicatedStorage").Shared.Gear)

local function playerOf(name: unknown): Player?
	if type(name) == "string" then
		local found = Players:FindFirstChild(name)
		return if found and found:IsA("Player") then found else nil
	end
	return Players:GetPlayers()[1]
end

local function entityOf(name: unknown): any
	if type(name) ~= "string" then
		local first = Players:GetPlayers()[1]
		return if first then Registry.forPlayer(first) else nil
	end
	local player = Players:FindFirstChild(name)
	if player and player:IsA("Player") then
		return Registry.forPlayer(player)
	end
	return nil
end

local function summary(entity: any): { [string]: any }
	return {
		name = entity.model.Name,
		kind = entity.kind,
		fighter = entity.fighterId,
		phase = entity.phase,
		health = math.floor(entity.humanoid.Health * 10) / 10,
		maxHealth = entity.humanoid.MaxHealth,
		ki = math.floor(entity.ki * 10) / 10,
		zone = entity.zone,
		rule = entity.rule,
		position = entity.root.Position,
		coins = entity.coins,
		sprouts = entity.sproutStacks,
	}
end

local debugFunction = Instance.new("BindableFunction")
debugFunction.Name = "Debug"
debugFunction.OnInvoke = function(command: string, a: any, b: any, c: any): any
	if command == "entities" then
		local list = {}
		for _, entity in Registry.all() do
			table.insert(list, summary(entity))
		end
		return list
	elseif command == "entity" then
		local entity = entityOf(a)
		return if entity then summary(entity) else nil
	elseif command == "cast" then
		-- cast(playerName?, slot, aimVector?)
		local entity = entityOf(a)
		if not entity then
			return false
		end
		return CombatService.tryMove(entity, b, if typeof(c) == "Vector3" then c else nil)
	elseif command == "ki" then
		local entity = entityOf(a)
		if entity then
			KiService.set(entity, if type(b) == "number" then b else 100)
			return entity.ki
		end
		return nil
	elseif command == "cooldowns" then
		local entity = entityOf(a)
		if entity then
			table.clear(entity.cooldowns)
			entity.m1ReadyAt = 0
			entity.dashReadyAt = 0
			return true
		end
		return false
	elseif command == "teleport" then
		local entity = entityOf(a)
		if entity and typeof(b) == "Vector3" then
			CombatService.teleport(entity, CFrame.new(b))
			return true
		end
		return false
	elseif command == "wake" then
		ThirstService.forceWake()
		return true
	elseif command == "wilds" then
		return WildsService.debug()
	elseif command == "thirst" then
		ThirstService.add(if type(a) == "number" then a else 100)
		return ThirstService.value()
	elseif command == "round" then
		-- round(): end the fight phase now; round("kills", playerName?, n) adds round kills
		if a == "kills" then
			local player = playerOf(b)
			if player then
				RoundService.addKills(player, if type(c) == "number" then c else 1)
			end
		elseif a ~= "peek" then
			RoundService.forceFinish()
		end
		return RoundService.snapshot()
	elseif command == "ascend" then
		local player = playerOf(a)
		if player then
			RoundService.forceAscend(player)
		end
		return if player then DataService.get(player) ~= nil and DataService.get(player).ascended else false
	elseif command == "profile" then
		local player = playerOf(a)
		return if player then DataService.get(player) else nil
	elseif command == "give" then
		-- give(playerName?, field, value): soulPoints / ichor numbers, or a gear key with a tier
		local player = playerOf(a)
		if not player then
			return false
		end
		DataService.update(player, function(d)
			if b == "soulPoints" or b == "ichor" then
				(d :: any)[b] += if type(c) == "number" then c else 1000
			elseif type(b) == "string" and d.gear[b] and type(c) == "string" and table.find(Gear.TIERS, c) then
				d.gear[b] = { tier = c :: any, level = 0 }
			end
		end)
		FighterService.refreshGear(player)
		return DataService.get(player)
	elseif command == "elixir" then
		local player = playerOf(a)
		if player then
			DataService.update(player, function(d)
				for _, god in Wilds.GODS do
					d.elixir[god] = true
				end
			end)
		end
		return true
	elseif command == "rift" then
		return RiftService.localRift(Players:GetPlayers())
	elseif command == "riftState" then
		return RiftService.debugSnapshot()
	elseif command == "godkill" then
		-- godkill(specId, playerName?): fell a god or the Master God, credited to the player
		return WildsService.debugKill(if type(a) == "string" then a else Wilds.MASTER_GOD, playerOf(b))
	elseif command == "forge" then
		local player = playerOf(a)
		if player and type(b) == "string" then
			return if c == "tier" then EconomyService.tierUp(player, b) else EconomyService.upgrade(player, b)
		end
		return false
	elseif command == "loadout" then
		-- loadout(playerName?, energyId?, weaponId?): set the saved loadout and respawn (QA, no cooldown)
		local player = playerOf(a)
		if not player then
			return false
		end
		DataService.update(player, function(d)
			if type(b) == "string" then
				d.energy = b
			end
			if type(c) == "string" then
				d.weapon = c
			end
		end)
		player:LoadCharacterAsync()
		return true
	end
	return `unknown command {command}`
end
debugFunction.Parent = script
