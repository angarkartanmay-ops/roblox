--!strict
-- The in-game "How to play" book (GUIDE button or H). Pure data: chapters of short sections
-- (rich text allowed). Numbers and lists are read from Constants, Rounds, Loadout, Gear, Wilds and
-- Products, so the book stays right when they are tuned.

local Constants = require("./Constants")
local Gear = require("./Gear")
local Loadout = require("./Loadout")
local Phases = require("./Phases")
local Products = require("./Products")
local Rounds = require("./Rounds")
local Wilds = require("./Wilds")

export type Row = { action: string, pc: string, pad: string, touch: string }
export type Section = {
	heading: string,
	text: string?,
	bullets: { string }?,
	rows: { Row }?,
}
export type Chapter = { id: string, icon: string, title: string, sections: { Section } }

local function loadoutBullets(): { string }
	local out = {}
	for _, e in Loadout.ENERGIES do
		table.insert(out, `<b>{e.name}</b>: {e.blurb}`)
	end
	for _, w in Loadout.WEAPONS do
		table.insert(out, `<b>{w.name}</b>: {w.blurb}`)
	end
	return out
end

local function cycleBullets(): { string }
	local out = {}
	for _, id in Phases.ORDER do
		local info = Phases.INFO[id]
		table.insert(
			out,
			`{info.glyph} <b>{info.name}</b> overcomes {Phases.OVERCOMES[id]} and feeds {Phases.GENERATES[id]}.`
		)
	end
	return out
end

local function islandBullets(): { string }
	local out = {}
	for _, region in Wilds.REGIONS do
		local boss = Wilds.creature(region.boss)
		local name = if boss then boss.name else region.boss
		table.insert(out, `<b>{region.title}</b> ({name}): {region.subtitle}.`)
	end
	return out
end

local function productBullets(): { string }
	local out = {}
	for _, p in Products.LIST do
		table.insert(out, `<b>{p.name}</b> ({p.robux} R$): {p.blurb}`)
	end
	return out
end

local function times(x: number): string
	return `{math.floor(x * 100 + 0.5) / 100}x`
end

local legendary = Gear.WEAPON_POWER.Legendary
local rankedLegendary = legendary ^ Gear.RANKED_POWER_EXPONENT

local CHAPTERS: { Chapter } = {
	{
		id = "basics",
		icon = "🌺",
		title = "Basics",
		sections = {
			{
				heading = "Welcome to the Far Shore",
				text = "You wake among the red spider lilies on the far bank of the river of the dead. Pick a Tao and a weapon, fight other souls, and climb toward the gods.",
			},
			{
				heading = "Ranked rounds",
				text = `Every round lasts {Rounds.LENGTH} seconds and is the same on every server. Most kills wins; the top {Rounds.PODIUM} stand on the podium. Only {Rounds.SAME_VICTIM_CAP} kills of the same soul count per round.`,
			},
			{
				heading = "If you fall",
				text = "At 0 health, or after a fall into the mist, you lose your streak and wake at the Ferry Landing a few seconds later.",
			},
		},
	},
	{
		id = "path",
		icon = "⛩️",
		title = "The Path",
		sections = {
			{
				heading = "The Path of the Six Gods",
				bullets = {
					"<b>1. Fight</b> ranked rounds on the Far Shore. Your kills feed the global daily board.",
					`<b>2. Ascend</b>: reach today's Top {Rounds.TOP_N} with {Rounds.ASCEND_MIN_DAILY}+ kills, or win {Rounds.PROVING_MARKS} rounds outright with {Rounds.PROVING_MIN_KILLS}+ kills. It is permanent.`,
					"<b>3. Cross</b> the bridges and ferry lanterns to the six god islands.",
					`<b>4. Hunt</b>: each god gives {Wilds.GOD_SOUL_POINTS} Soul Points and {Wilds.GOD_ICHOR} Ichor. Your first kill of each also gives its piece of the Elixir of Life.`,
					"<b>5. Yomi</b>: combine all six pieces at the shrine, invite a party and cross. Friendly fire is on. The last hit on the Master God earns GOLDEN and a month of GODLIKE.",
				},
			},
			{ heading = "The six islands", bullets = islandBullets() },
			{
				heading = "The Thirsting Elder",
				text = "As the fighting builds, the Elder wakes on the Far Shore. Fell it within 4 minutes for Lily Petals, or it drinks its fill and sinks away.",
			},
		},
	},
	{
		id = "controls",
		icon = "🎮",
		title = "Controls",
		sections = {
			{
				heading = "Fighting",
				rows = {
					{ action = "M1 attack (hold)", pc = "Left click", pad = "R2", touch = "ATTACK" },
					{ action = "Block / parry", pc = "F (hold)", pad = "L2", touch = "BLOCK" },
					{ action = "Dash", pc = "Q", pad = "B", touch = "DASH" },
					{ action = "Abilities 1-4", pc = "1 2 3 4", pad = "X Y L1 R1", touch = "Ability buttons" },
					{ action = "Ultimate", pc = "G", pad = "D-pad Up", touch = "ULT" },
					{ action = "Mend (hold)", pc = "R", pad = "D-pad Left", touch = "MEND" },
					{ action = "Shift lock (toggle)", pc = "Shift", pad = "-", touch = "🔒 (top bar)" },
				},
			},
			{
				heading = "Menus",
				rows = {
					{ action = "Tao select", pc = "T", pad = "D-pad Down", touch = "TAO" },
					{ action = "Arsenal", pc = "B", pad = "D-pad Right", touch = "ARSENAL" },
					{ action = "Boards", pc = "L", pad = "R3", touch = "BOARDS" },
					{ action = "World map", pc = "M", pad = "Select", touch = "Minimap" },
					{ action = "This guide", pc = "H", pad = "GUIDE button", touch = "?" },
				},
			},
		},
	},
	{
		id = "loadout",
		icon = "⚔️",
		title = "Loadouts",
		sections = {
			{
				heading = "Mix and match",
				text = `Your Tao gives abilities 1-4 and the ultimate. Your weapon gives the M1 chain. Any Tao works with any weapon: {#Loadout.ENERGIES * #Loadout.WEAPONS} builds. Change them in the Arsenal.`,
				bullets = loadoutBullets(),
			},
		},
	},
	{
		id = "tao",
		icon = "☯️",
		title = "Five Tao",
		sections = {
			{ heading = "The cycle", bullets = cycleBullets() },
			{
				heading = "What it means",
				text = `Hit a Tao you overcome for {times(Constants.OVERCOME_DAMAGE)} damage and {times(
					Constants.OVERCOME_GUARD
				)} guard damage. Hit the Tao that overcomes you for {times(Constants.RESISTED_DAMAGE)}. Hit a Tao you feed for {times(
					Constants.FEEDING_DAMAGE
				)}, and some of your Ki goes to them.`,
			},
		},
	},
	{
		id = "combat",
		icon = "🥋",
		title = "Combat",
		sections = {
			{
				heading = "The rules",
				bullets = {
					`<b>M1 chain</b>: {Constants.COMBO_HITS} hits, resets after {Constants.COMBO_RESET} s. The last hit is a finisher.`,
					`<b>Block</b>: hold to guard. If your guard breaks you are stunned for {Constants.GUARD_BREAK_STUN} s.`,
					`<b>Parry</b>: raise your block within {Constants.PARRY_WINDOW} s of a hit.`,
					`<b>Ki</b> (max {Constants.KI_MAX}) fills as you deal and take damage. Hold <b>Mend</b> to turn it into health. Mend is locked for {Constants.MEND_LOCKOUT} s after a hit.`,
					`<b>Lily Petals</b>: {Constants.PETALS_PER_KILL} per kill, +{Constants.PETALS_PER_STREAK_STEP} per streak step.`,
				},
			},
		},
	},
	{
		id = "forge",
		icon = "🔨",
		title = "Forge & Shop",
		sections = {
			{
				heading = "Gear tiers",
				text = `Weapons and the Godrobe come in {table.concat(Gear.TIERS, ", ")}. Forge levels and tier-ups cost Soul Points (from camps and gods) and Ichor (from gods).`,
			},
			{
				heading = "Fair ranked",
				text = `In soul-against-soul fights on the Far Shore, gear is softened: a Legendary's {times(legendary)} becomes about {times(
					rankedLegendary
				)}, and armour counts half. The islands, the gods and Yomi use full gear.`,
			},
			{
				heading = "Robux shop (no loot boxes)",
				bullets = productBullets(),
			},
		},
	},
	{
		id = "tips",
		icon = "💡",
		title = "Tips",
		sections = {
			{
				heading = "From the ferryman",
				bullets = {
					"Check the relation marker over an enemy before you commit. A good matchup is a lot of extra damage.",
					"Parry beats an M1 chain. Practise the timing on the dummies.",
					"Turn on shift lock (Shift) to keep facing your target while you circle it.",
					"Mend between fights, not during them.",
					"Gods are group fights. Bring friends.",
					"In Yomi, watch your party near the end: only the last hit counts.",
				},
			},
		},
	},
}

local Manual = {}

Manual.TITLE = "HOW TO PLAY"
Manual.CHAPTERS = CHAPTERS

return table.freeze(Manual)
