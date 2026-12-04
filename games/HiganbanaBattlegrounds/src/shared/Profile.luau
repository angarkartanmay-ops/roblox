--!strict
-- The saved soul: what DataService keeps in the DataStore for each player. Pure schema, defaults and
-- a forgiving `migrate` that turns anything loaded (an old version, a hand-edited record, nil) into a
-- valid current profile. profile.spec covers it.

local Gear = require("./Gear")
local Loadout = require("./Loadout")

export type GearItem = Gear.Item

export type Data = {
	version: number,
	energy: string,
	weapon: string,
	gear: { [string]: GearItem }, -- weapon type id or Loadout.ARMOUR_KEY -> item
	soulPoints: number,
	ichor: number,
	elixir: { [string]: boolean }, -- god id -> holds its Elixir of Life piece
	ascended: boolean,
	killsAllTime: number,
	bestRound: number,
	provingMarks: number, -- rounds won outright (Rounds.earnsMark); PROVING_MARKS Ascend
	golden: boolean, -- the GOLDEN achievement: landed the last hit on the Master God
	godlikeUntil: number, -- os.time() the animated GODLIKE name lasts until
	riftsWon: number,
	receipts: { string }, -- recent purchase ids, newest last (ProcessReceipt idempotency)
}

local Profile = {}

Profile.VERSION = 1
Profile.RECEIPT_MEMORY = 200
Profile.MAX_CURRENCY = 1e9

local function number(value: unknown, fallback: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback -- not a number, or NaN
	end
	-- a huge (or infinite) value is capped, never wiped to the fallback
	return math.clamp(value, -(Profile.MAX_CURRENCY - 1), Profile.MAX_CURRENCY - 1)
end

local function item(value: unknown): GearItem
	if type(value) == "table" then
		local raw = value :: { [string]: unknown }
		local tier = raw.tier
		if Gear.isTier(tier) then
			local t = tier :: Gear.Tier
			local result: GearItem = { tier = t, level = Gear.clampLevel(t, number(raw.level, 0)) }
			return result
		end
	end
	local common: GearItem = { tier = "Common", level = 0 }
	return common
end

function Profile.default(): Data
	local gear: { [string]: GearItem } = {}
	for _, weapon in Loadout.WEAPONS do
		gear[weapon.id] = { tier = "Common", level = 0 }
	end
	gear[Loadout.ARMOUR_KEY] = { tier = "Common", level = 0 }
	return {
		version = Profile.VERSION,
		energy = Loadout.DEFAULT_ENERGY,
		weapon = Loadout.DEFAULT_WEAPON,
		gear = gear,
		soulPoints = 0,
		ichor = 0,
		elixir = {},
		ascended = false,
		killsAllTime = 0,
		bestRound = 0,
		provingMarks = 0,
		golden = false,
		godlikeUntil = 0,
		riftsWon = 0,
		receipts = {},
	}
end

-- Any loaded value -> a valid current profile. Never throws.
function Profile.migrate(raw: unknown): Data
	local data = Profile.default()
	if type(raw) ~= "table" then
		return data
	end
	local old = raw :: { [string]: any }
	if Loadout.energy(old.energy) then
		data.energy = old.energy
	end
	if Loadout.weapon(old.weapon) then
		data.weapon = old.weapon
	end
	if type(old.gear) == "table" then
		for key in data.gear do
			if old.gear[key] ~= nil then
				data.gear[key] = item(old.gear[key])
			end
		end
	end
	data.soulPoints = math.max(0, math.floor(number(old.soulPoints, 0)))
	data.ichor = math.max(0, math.floor(number(old.ichor, 0)))
	if type(old.elixir) == "table" then
		for god, held in old.elixir do
			if type(god) == "string" and held == true then
				data.elixir[god] = true
			end
		end
	end
	data.ascended = old.ascended == true
	data.killsAllTime = math.max(0, math.floor(number(old.killsAllTime, 0)))
	data.bestRound = math.max(0, math.floor(number(old.bestRound, 0)))
	data.provingMarks = math.max(0, math.floor(number(old.provingMarks, 0)))
	data.golden = old.golden == true
	data.godlikeUntil = math.max(0, number(old.godlikeUntil, 0))
	data.riftsWon = math.max(0, math.floor(number(old.riftsWon, 0)))
	if type(old.receipts) == "table" then
		for _, id in old.receipts do
			if type(id) == "string" then
				table.insert(data.receipts, id)
			end
		end
		while #data.receipts > Profile.RECEIPT_MEMORY do
			table.remove(data.receipts, 1)
		end
	end
	return data
end

function Profile.hasReceipt(data: Data, purchaseId: string): boolean
	return table.find(data.receipts, purchaseId) ~= nil
end

function Profile.addReceipt(data: Data, purchaseId: string)
	table.insert(data.receipts, purchaseId)
	while #data.receipts > Profile.RECEIPT_MEMORY do
		table.remove(data.receipts, 1)
	end
end

-- How many Elixir pieces are held, out of the ids in `gods`.
function Profile.elixirCount(data: Data, gods: { string }): number
	local count = 0
	for _, god in gods do
		if data.elixir[god] then
			count += 1
		end
	end
	return count
end

function Profile.isGodlike(data: Data, now: number): boolean
	return data.godlikeUntil > now
end

return table.freeze(Profile)
