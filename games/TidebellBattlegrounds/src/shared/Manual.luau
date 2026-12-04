--!strict
-- The in-game "How to play" book (the ? button or H). Pure data: chapters of short sections (rich
-- text allowed). Champions, moves, the element wheel and combat numbers are read from Fighters,
-- Elements and Constants, so the book stays right when they are tuned. The Tide Warden numbers
-- mirror BossService's CONFIG (server-only), so they are written out here.

local Constants = require("./Constants")
local Elements = require("./Elements")
local Fighters = require("./Fighters")

export type Row = { action: string, pc: string, pad: string, touch: string }
export type Section = {
	heading: string,
	text: string?,
	bullets: { string }?,
	rows: { Row }?,
}
export type Chapter = { id: string, icon: string, title: string, sections: { Section } }

local function pct(x: number): string
	return `{math.floor(math.abs(x - 1) * 100 + 0.5)}%`
end

local function championSections(): { Section }
	local out: { Section } = {}
	for _, f in Fighters.LIST do
		local info = Elements.INFO[f.element]
		local moves = {}
		for _, move in f.moves do
			local key = if move.slot == "Ultimate" then "G" else string.sub(move.slot, -1)
			table.insert(moves, `<b>[{key}] {move.name}</b>: {move.description}`)
		end
		table.insert(out, {
			heading = `{info.glyph} {f.displayName}: {f.element} {f.role} {string.rep("★", f.difficulty)}`,
			text = `<i>{f.title}.</i> {f.blurb}`,
			bullets = moves,
		})
	end
	return out
end

local function wheelBullets(): { string }
	local out = {}
	for _, attacker in Elements.ORDER do
		local beats = {}
		for _, defender in Elements.ORDER do
			if Elements.beats(attacker, defender) then
				table.insert(beats, defender)
			end
		end
		local info = Elements.INFO[attacker]
		table.insert(out, `{info.glyph} <b>{attacker}</b> beats {table.concat(beats, " and ")}: {info.verb}.`)
	end
	return out
end

local CHAPTERS: { Chapter } = {
	{
		id = "basics",
		icon = "🔔",
		title = "Basics",
		sections = {
			{
				heading = "When the bell rises, the island rises",
				text = "Five champions, each sworn to one of the Five Great Elements, fight on the drowned temple-island of Kanejima. Only the last one standing may strike the Tide Bell.",
			},
			{
				heading = "What to do",
				bullets = {
					"Pick a champion at the altar on the Shrine of Arrival (south). The shrine is a safe zone.",
					"Practise on the dummies at the Training Grounds (west).",
					"Fight in the Toll Plaza (centre). Use the broken pillars for cover.",
					"When the Tide Warden climbs out by the Bell Tower (north), team up to bring it down.",
				},
			},
			{
				heading = "Bell Shards",
				text = `+{Constants.SHARDS_PER_KILL} per kill, +{Constants.SHARDS_PER_STREAK_STEP} per streak step above 2, +30 for helping beat the Warden. Streaks of {table.concat(
					Constants.STREAK_ANNOUNCE,
					", "
				)} are announced to the server.`,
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
					{ action = "Choose champion", pc = "T", pad = "D-pad Down", touch = "Badge" },
					{ action = "This guide", pc = "H", pad = "? button", touch = "?" },
					{ action = "Shift lock (toggle)", pc = "Shift", pad = "-", touch = "🔓 (beside ?)" },
				},
			},
			{
				heading = "Aiming",
				text = "Attacks turn your champion toward the camera. For full control, turn on shift lock (Shift or the 🔓 button): your champion then always faces where you look, and the cursor comes back by itself while a menu is open.",
			},
		},
	},
	{
		id = "champions",
		icon = "🥷",
		title = "Champions",
		sections = championSections(),
	},
	{
		id = "wheel",
		icon = "☯️",
		title = "Elements",
		sections = {
			{
				heading = "The element wheel",
				text = `Every element beats two others and loses to two. An advantaged hit deals +{pct(
					Elements.ADVANTAGE_DAMAGE
				)} damage and +{pct(Elements.ADVANTAGE_GUARD)} guard damage; a disadvantaged hit deals -{pct(
					Elements.DISADVANTAGE_DAMAGE
				)}. Mirror matches are even.`,
				bullets = wheelBullets(),
			},
		},
	},
	{
		id = "combat",
		icon = "⚔️",
		title = "Combat",
		sections = {
			{
				heading = "The rules",
				bullets = {
					`<b>M1 chain</b>: {Constants.COMBO_HITS} hits, resets after {Constants.COMBO_RESET} s. The last hit knocks back.`,
					`<b>Block</b>: front only. Stops M1s; abilities still deal {Constants.BLOCK_ABILITY_FACTOR * 100}%. It drains a {Constants.GUARD_MAX}-point guard.`,
					`<b>Guard break</b>: at 0 guard, or from a guard-breaking move, you are stunned for {Constants.GUARD_BREAK_STUN} s.`,
					`<b>Parry</b>: block within {Constants.PARRY_WINDOW} s of an M1 landing to stun the attacker for {Constants.PARRY_STUN} s.`,
					`<b>Dash</b>: {Constants.DASH_COOLDOWN} s cooldown.`,
					`<b>Resonance</b> fills as you deal and take damage. At {Constants.RESONANCE_MAX} the ultimate unlocks.`,
				},
			},
			{
				heading = "Statuses",
				text = "Stun (no actions), Slow, Silence (no abilities), Burn (damage over time), Stone Skin (takes less damage).",
			},
		},
	},
	{
		id = "warden",
		icon = "🗿",
		title = "Tide Warden",
		sections = {
			{
				heading = "The world boss",
				text = "A colossus of barnacled bronze. It wakes a few minutes into every server and again 6 minutes after each defeat. It cannot be stunned or knocked back, and it gets tougher with more players. Below 40% health it enrages.",
			},
			{
				heading = "Read the warnings",
				bullets = {
					"<b>Bell Slam</b>: a red ring under a player. Step out of it.",
					"<b>Undertow Sweep</b>: a red cone in front. Get behind or beside it.",
					"<b>Tide Toll</b>: it raises its arms, then a shock ring rolls outward. Jump over it!",
				},
			},
			{
				heading = "Reward",
				text = "Deal at least 4% of its health to share the reward: 30 Bell Shards and Tide-Blessed (+10% damage for 90 s). It is a Water spirit, so Wind and Void champions hit it hardest.",
			},
		},
	},
	{
		id = "tips",
		icon = "💡",
		title = "Tips",
		sections = {
			{
				heading = "From the bell-keeper",
				bullets = {
					"Quake Stomp breaks guard. Use it on anyone hiding behind a block.",
					"Against the Bell Monk, bait out Resonant Ward before you swing.",
					"If the Warden is about to wake, hold your ultimate for it.",
					"Losing a fight? Run back to the shrine. Nobody can hurt you there.",
				},
			},
		},
	},
}

local Manual = {}

Manual.TITLE = "HOW TO PLAY"
Manual.CHAPTERS = CHAPTERS

return table.freeze(Manual)
