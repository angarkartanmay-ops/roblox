--!strict
-- The Forge and the rewards that feed it. Every price check runs here on the server (Gear.luau):
--   upgrade(key)  one level for Soul Points (and Ichor from level 5)
--   tierUp(key)   Common -> Rare -> Epic at max level, for Ichor and Soul Points
-- Legendary is never forged (ShopService sells it). Rewards: Soul Points for every creature a
-- soul kills, Ichor and Soul Points for a share of a god, and the god's Elixir piece on the first
-- felling. Changes re-dress the live character through FighterService.refreshGear.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Gear = require(ReplicatedStorage.Shared.Gear)
local Loadout = require(ReplicatedStorage.Shared.Loadout)
local Wilds = require(ReplicatedStorage.Shared.Wilds)
local Net = require("../Lib/Net")
local Analytics = require("../Lib/Analytics")
local DataService = require("./DataService")
local FighterService = require("./FighterService")
local StatsService = require("./StatsService")

local EconomyService = {}

local GOLD = Color3.fromRGB(255, 205, 120)

local function validKey(key: unknown): string?
	if key == Loadout.ARMOUR_KEY then
		return Loadout.ARMOUR_KEY
	end
	local weapon = Loadout.weapon(key)
	return if weapon then weapon.id else nil
end

local function labelOf(key: string): string
	if key == Loadout.ARMOUR_KEY then
		return "Godrobe"
	end
	local weapon = Loadout.weapon(key)
	return if weapon then weapon.name else key
end

function EconomyService.upgrade(player: Player, key: string): boolean
	local data = DataService.get(player)
	if not data then
		return false
	end
	local item = data.gear[key]
	if not item then
		return false
	end
	local cost = Gear.upgradeCost(item)
	if not cost then
		StatsService.toast(player, `{labelOf(key)} is at its max level.`)
		return false
	end
	if not Gear.canAfford(cost, data.soulPoints, data.ichor) then
		StatsService.toast(player, `Need {cost.soulPoints} Soul Points and {cost.ichor} Ichor.`)
		return false
	end
	DataService.update(player, function(d)
		d.soulPoints -= cost.soulPoints
		d.ichor -= cost.ichor
		d.gear[key] = Gear.addLevels(item, 1)
	end)
	local forge = Enum.AnalyticsEconomyTransactionType.Shop
	Analytics.economy(player, false, "SoulPoints", cost.soulPoints, data.soulPoints, forge, `Upgrade_{key}`)
	Analytics.economy(player, false, "Ichor", cost.ichor, data.ichor, forge, `Upgrade_{key}`)
	StatsService.toast(player, `{labelOf(key)} forged to {Gear.label(data.gear[key])}.`)
	FighterService.refreshGear(player)
	return true
end

function EconomyService.tierUp(player: Player, key: string): boolean
	local data = DataService.get(player)
	if not data then
		return false
	end
	local item = data.gear[key]
	if not item then
		return false
	end
	local nextTier = Gear.nextEarnableTier(item.tier)
	local cost = Gear.tierUpCost(item)
	if not nextTier or not cost then
		if item.tier == "Epic" then
			StatsService.toast(player, "Epic is the highest tier the Forge can reach. Legendary is in the Shop.")
		else
			StatsService.toast(player, `Max out {labelOf(key)} (+{Gear.maxLevel(item.tier)}) first.`)
		end
		return false
	end
	if not Gear.canAfford(cost, data.soulPoints, data.ichor) then
		StatsService.toast(player, `Need {cost.soulPoints} Soul Points and {cost.ichor} Ichor.`)
		return false
	end
	DataService.update(player, function(d)
		d.soulPoints -= cost.soulPoints
		d.ichor -= cost.ichor
		local forged: Gear.Item = { tier = nextTier, level = 0 }
		d.gear[key] = forged
	end)
	local forge = Enum.AnalyticsEconomyTransactionType.Shop
	Analytics.economy(player, false, "SoulPoints", cost.soulPoints, data.soulPoints, forge, `TierUp_{key}_{nextTier}`)
	Analytics.economy(player, false, "Ichor", cost.ichor, data.ichor, forge, `TierUp_{key}_{nextTier}`)
	StatsService.announce(`{player.DisplayName} forged a {nextTier} {labelOf(key)}!`, GOLD)
	FighterService.refreshGear(player)
	return true
end

-- A creature or god died with `player` credited (or sharing a god's kill).
function EconomyService.rewardKill(player: Player, spec: Wilds.Creature)
	local soul = Wilds.soulPointsOf(spec)
	local ichor = Wilds.ichorOf(spec)
	local piece = false
	DataService.update(player, function(d)
		d.soulPoints += soul
		d.ichor += ichor
		if Wilds.isGod(spec.id) and not d.elixir[spec.id] then
			d.elixir[spec.id] = true
			piece = true
		end
	end)
	local after = DataService.get(player)
	if after then
		local gameplay = Enum.AnalyticsEconomyTransactionType.Gameplay
		Analytics.economy(player, true, "SoulPoints", soul, after.soulPoints, gameplay, spec.id)
		Analytics.economy(player, true, "Ichor", ichor, after.ichor, gameplay, spec.id)
	end
	if ichor > 0 then
		StatsService.toast(player, `+{soul} Soul Points, +{ichor} Ichor  ·  {spec.name}`)
	else
		StatsService.toast(player, `+{soul} Soul Points  ·  {spec.name}`)
	end
	if piece then
		local data = DataService.get(player)
		local count = 0
		if data then
			for _, god in Wilds.GODS do
				if data.elixir[god] then
					count += 1
				end
			end
		end
		StatsService.announce(
			`{player.DisplayName} claimed {spec.name}'s piece of the Elixir of Life ({count}/{#Wilds.GODS})!`,
			GOLD
		)
		if count == 1 then
			Analytics.path(player, Analytics.PATH.FirstPiece, "FirstPiece")
		end
		if count >= #Wilds.GODS then
			Analytics.path(player, Analytics.PATH.SixPieces, "SixPieces")
			StatsService.toast(player, "All six pieces! Bring them to the Elixir Shrine on the Ferry Landing.")
		end
		task.spawn(DataService.flush, player)
	end
end

function EconomyService.start(_self: any)
	Net.Request.OnServerEvent:Connect(function(player, action, a)
		if action ~= "upgrade" and action ~= "tierUp" then
			return
		end
		if not Net.allowRequest(player, 2) then
			return
		end
		local key = validKey(a)
		if not key then
			return
		end
		if action == "upgrade" then
			EconomyService.upgrade(player, key)
		else
			EconomyService.tierUp(player, key)
		end
	end)
end

return EconomyService
