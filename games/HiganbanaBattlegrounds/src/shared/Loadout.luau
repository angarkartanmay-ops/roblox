--!strict
-- The loadout: a TAO Energy, a weapon and armour, mixed and matched.
--
--   Energy  = one of the Five Phases. It brings that phase's abilities 1-4, its ultimate, its
--             passive, its worn kit, its health and its walk speed (from the phase's soul in
--             Fighters.luau).
--   Weapon  = one of five weapon types. It brings the M1 chain, its idle stance and the held model
--             (from the soul that carried it). Any Energy can wield any weapon: 25 combinations.
--   Armour  = one robe, tiered like the weapons (Gear.luau).
--
-- The server keeps `entity.fighterId` = the Energy's soul (abilities, passives, VFX) and
-- `entity.weaponStyle` = the weapon's soul (M1 chain). Characters carry both as the attributes
-- "Fighter" and "WeaponStyle" so clients predict and animate the same chain.

local Fighters = require("./Fighters")
local Types = require("./Types")

type FighterSpec = Types.FighterSpec
type PhaseId = Types.PhaseId

export type Energy = {
	id: PhaseId,
	name: string,
	fighterId: string,
	blurb: string,
}

export type WeaponType = {
	id: string,
	name: string,
	fighterId: string, -- the soul whose M1 chain and model this weapon uses
	blurb: string,
}

local Loadout = {}

Loadout.ENERGIES = {
	{ id = "Wood", name = "Wood Tao", fighterId = "Tsuta", blurb = "Roots, seeds and grafts. Control and sustain." },
	{ id = "Fire", name = "Fire Tao", fighterId = "Hibiki", blurb = "Drumbeats and flame. A rhythm bruiser." },
	{
		id = "Earth",
		name = "Earth Tao",
		fighterId = "Iwao",
		blurb = "Stomps, grips and the ring. Heavy and hard to move.",
	},
	{ id = "Metal", name = "Metal Tao", fighterId = "Kanemori", blurb = "Chains and edicts. Catch, bind and punish." },
	{
		id = "Water",
		name = "Water Tao",
		fighterId = "Rokumon",
		blurb = "Mist, tolls and the river. Tricky and far-reaching.",
	},
} :: { Energy }

Loadout.WEAPONS = {
	{
		id = "Wagasa",
		name = "War Umbrella",
		fighterId = "Tsuta",
		blurb = "Steady 4-hit chain; the last strike snaps open.",
	},
	{
		id = "TaikoBachi",
		name = "Twin Drumsticks",
		fighterId = "Hibiki",
		blurb = "The fastest chain; the finisher bursts into flame.",
	},
	{ id = "StoneBracer", name = "Stone Gauntlets", fighterId = "Iwao", blurb = "Slow, heavy palms that hit hardest." },
	{ id = "Jitte", name = "Iron Jitte", fighterId = "Kanemori", blurb = "Quick parrying strikes." },
	{ id = "FerryOar", name = "Ferry Oar", fighterId = "Rokumon", blurb = "The longest reach of any weapon." },
} :: { WeaponType }

Loadout.DEFAULT_ENERGY = "Wood"
Loadout.DEFAULT_WEAPON = "Wagasa"
Loadout.ARMOUR_KEY = "Armour"

local energyById: { [string]: Energy } = {}
for _, energy in Loadout.ENERGIES do
	energyById[energy.id] = energy
end
local weaponById: { [string]: WeaponType } = {}
local weaponByFighter: { [string]: WeaponType } = {}
for _, weapon in Loadout.WEAPONS do
	weaponById[weapon.id] = weapon
	weaponByFighter[weapon.fighterId] = weapon
end

function Loadout.energy(id: unknown): Energy?
	return if type(id) == "string" then energyById[id] else nil
end

function Loadout.weapon(id: unknown): WeaponType?
	return if type(id) == "string" then weaponById[id] else nil
end

function Loadout.weaponOfFighter(fighterId: string?): WeaponType?
	return if fighterId then weaponByFighter[fighterId] else nil
end

-- The soul that supplies an Energy's kit.
function Loadout.energyFighter(id: unknown): FighterSpec
	local energy = Loadout.energy(id) or energyById[Loadout.DEFAULT_ENERGY]
	return Fighters.getOrDefault(energy.fighterId)
end

-- The soul that supplies a weapon's M1 chain and model.
function Loadout.weaponFighter(id: unknown): FighterSpec
	local weapon = Loadout.weapon(id) or weaponById[Loadout.DEFAULT_WEAPON]
	return Fighters.getOrDefault(weapon.fighterId)
end

-- The M1 chain for a character, from its "WeaponStyle" (the weapon's soul id); falls back to the
-- Energy's own chain.
function Loadout.m1Of(energyFighter: FighterSpec, weaponStyle: unknown): Types.M1Spec
	local weaponSoul = if type(weaponStyle) == "string" then Fighters.get(weaponStyle) else nil
	return (weaponSoul or energyFighter).m1
end

return Loadout
