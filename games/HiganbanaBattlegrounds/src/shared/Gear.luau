--!strict
-- Gear: the tier ladder (Common, Rare, Epic, Legendary) for weapons and armour, upgrade levels, the
-- costs of the Forge and the power each piece adds in combat. Pure data and maths, so the Forge, the
-- shop, the loadout screen and the damage path all read one table.
--
-- Common, Rare and Epic are earned: Soul Points (from creatures) buy levels, Ichor (from the gods)
-- buys tier-ups. Legendary is sold for Robux only and is never earnable (gear.spec checks this).

local Gear = {}

-- One of TIERS ("Common" | "Rare" | "Epic" | "Legendary"). Kept as string: saved profiles and
-- remote data arrive as plain strings, and Gear.isTier validates them at the edge.
export type Tier = string
export type Kind = "Weapon" | "Armour"
export type Item = { tier: Tier, level: number }
export type Cost = { soulPoints: number, ichor: number }

Gear.TIERS = { "Common", "Rare", "Epic", "Legendary" } :: { Tier }

Gear.TIER_INDEX = table.freeze({ Common = 1, Rare = 2, Epic = 3, Legendary = 4 }) :: { [string]: number }

-- RGB 0..255 for cards, nameplates and the weapon's tint.
Gear.TIER_COLORS = table.freeze({
	Common = { 186, 186, 180 },
	Rare = { 70, 150, 255 },
	Epic = { 176, 82, 255 },
	Legendary = { 255, 196, 64 },
}) :: { [string]: { number } }

-- Weapon damage multiplier per tier: every hit, ability and burn the wielder deals.
-- Legendary +0 (3.5) sits clearly above a maxed Epic (1.75 x 1.6 = 2.8): gear.spec keeps it so.
Gear.WEAPON_POWER = table.freeze({ Common = 1.0, Rare = 1.3, Epic = 1.75, Legendary = 3.5 }) :: { [string]: number }
Gear.WEAPON_LEVEL_BONUS = 0.06 -- +6% of the tier's power per level

-- Armour: damage reduction and bonus max health per tier.
Gear.ARMOUR_REDUCTION = table.freeze({ Common = 0.05, Rare = 0.15, Epic = 0.26, Legendary = 0.42 }) :: {
	[string]: number,
}
Gear.ARMOUR_LEVEL_REDUCTION = 0.01
Gear.ARMOUR_CAP = 0.6 -- Legendary against Legendary still ends
Gear.ARMOUR_HEALTH = table.freeze({ Common = 0, Rare = 20, Epic = 50, Legendary = 120 }) :: { [string]: number }
Gear.ARMOUR_LEVEL_HEALTH = 4

Gear.MAX_LEVEL = table.freeze({ Common = 10, Rare = 10, Epic = 10, Legendary = 15 }) :: { [string]: number }

-- Forge prices. A level costs SOUL_BASE[tier] * SOUL_GROWTH^level Soul Points; from level 5 on it
-- also costs Ichor. A tier-up needs the item at its max level and resets it to level 0.
Gear.SOUL_BASE = table.freeze({ Common = 40, Rare = 110, Epic = 260, Legendary = 600 }) :: { [string]: number }
Gear.SOUL_GROWTH = 1.32
Gear.ICHOR_FROM_LEVEL = 5
Gear.TIER_UP = table.freeze({
	Common = { soulPoints = 900, ichor = 6 },
	Rare = { soulPoints = 3200, ichor = 24 },
}) :: { [string]: Cost }

function Gear.isTier(value: unknown): boolean
	return type(value) == "string" and Gear.TIER_INDEX[value] ~= nil
end

function Gear.maxLevel(tier: Tier): number
	return Gear.MAX_LEVEL[tier] or 10
end

function Gear.clampLevel(tier: Tier, level: number): number
	return math.clamp(math.floor(level), 0, Gear.maxLevel(tier))
end

-- The wielder's damage multiplier for a weapon item (nil: bare Common level 0).
function Gear.weaponPower(item: Item?): number
	if not item then
		return 1
	end
	local base = Gear.WEAPON_POWER[item.tier] or 1
	return base * (1 + Gear.WEAPON_LEVEL_BONUS * Gear.clampLevel(item.tier, item.level))
end

-- The ranked arena (the Far Shore, soul against soul) softens gear so a round is still won by
-- play: power is square-rooted (Legendary 3.5x -> 1.87x, a maxed Epic 2.8x -> 1.67x, Common stays
-- 1x) and armour reduction is halved. The islands, gods and the Rift keep full gear power.
Gear.RANKED_POWER_EXPONENT = 0.5
Gear.RANKED_ARMOUR_SCALE = 0.5

function Gear.rankedPower(power: number): number
	return math.max(1, power) ^ Gear.RANKED_POWER_EXPONENT
end

function Gear.rankedArmour(reduction: number): number
	return math.clamp(reduction, 0, Gear.ARMOUR_CAP) * Gear.RANKED_ARMOUR_SCALE
end

-- The fraction of incoming damage an armour item removes, capped at ARMOUR_CAP.
function Gear.armourReduction(item: Item?): number
	if not item then
		return 0
	end
	local base = Gear.ARMOUR_REDUCTION[item.tier] or 0
	local total = base + Gear.ARMOUR_LEVEL_REDUCTION * Gear.clampLevel(item.tier, item.level)
	return math.min(Gear.ARMOUR_CAP, total)
end

-- Bonus max health an armour item adds.
function Gear.armourHealth(item: Item?): number
	if not item then
		return 0
	end
	return (Gear.ARMOUR_HEALTH[item.tier] or 0) + Gear.ARMOUR_LEVEL_HEALTH * Gear.clampLevel(item.tier, item.level)
end

-- The price of the next level, or nil at max level.
function Gear.upgradeCost(item: Item): Cost?
	if item.level >= Gear.maxLevel(item.tier) then
		return nil
	end
	local soul = math.floor((Gear.SOUL_BASE[item.tier] or 40) * Gear.SOUL_GROWTH ^ item.level + 0.5)
	local ichor = if item.level >= Gear.ICHOR_FROM_LEVEL
		then (item.level - Gear.ICHOR_FROM_LEVEL + 1) * Gear.TIER_INDEX[item.tier]
		else 0
	return { soulPoints = soul, ichor = ichor }
end

-- The next tier an item can be forged to with Ichor, or nil (Epic and Legendary cannot).
function Gear.nextEarnableTier(tier: Tier): Tier?
	if tier == "Common" then
		return "Rare"
	elseif tier == "Rare" then
		return "Epic"
	end
	return nil
end

-- The price of a tier-up, or nil when the item cannot be tiered up (not maxed, or no earnable tier).
function Gear.tierUpCost(item: Item): Cost?
	if Gear.nextEarnableTier(item.tier) == nil or item.level < Gear.maxLevel(item.tier) then
		return nil
	end
	return Gear.TIER_UP[item.tier]
end

function Gear.canAfford(cost: Cost, soulPoints: number, ichor: number): boolean
	return soulPoints >= cost.soulPoints and ichor >= cost.ichor
end

-- `item` after `levels` bought levels (Robux level packs), clamped at max.
function Gear.addLevels(item: Item, levels: number): Item
	return { tier = item.tier, level = Gear.clampLevel(item.tier, item.level + levels) }
end

-- Is `a` strictly better than `b` (tier first, then level)?
function Gear.better(a: Item, b: Item?): boolean
	if not b then
		return true
	end
	local ta, tb = Gear.TIER_INDEX[a.tier], Gear.TIER_INDEX[b.tier]
	if ta ~= tb then
		return ta > tb
	end
	return a.level > b.level
end

-- Display label: "Epic +7".
function Gear.label(item: Item): string
	if item.level > 0 then
		return `{item.tier} +{item.level}`
	end
	return item.tier
end

return table.freeze(Gear)
