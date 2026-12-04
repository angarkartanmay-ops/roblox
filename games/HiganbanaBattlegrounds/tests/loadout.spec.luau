--!strict
-- The loadout and the save: every Energy x Weapon pair resolves to a full kit with real poses, the
-- profile migrates anything to a valid save, rounds line up across servers, and every Robux product
-- is well formed.

local Harness = require("./harness")
local Constants = require("../src/shared/Constants")
local Gear = require("../src/shared/Gear")
local Loadout = require("../src/shared/Loadout")
local Phases = require("../src/shared/Phases")
local Poses = require("../src/shared/Poses")
local Products = require("../src/shared/Products")
local Profile = require("../src/shared/Profile")
local Rounds = require("../src/shared/Rounds")
local Wilds = require("../src/shared/Wilds")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("Loadout", function()
	it("offers one Energy per phase", function()
		expect(#Loadout.ENERGIES):toBe(#Phases.ORDER)
		for _, phase in Phases.ORDER do
			local energy = Loadout.energy(phase)
			expect(energy ~= nil, phase):toBeTruthy()
			if energy then
				expect(Loadout.energyFighter(energy.id).phase, phase):toBe(phase)
			end
		end
	end)

	it("resolves all 25 Energy x Weapon tally to a full kit", function()
		local combos = 0
		for _, energy in Loadout.ENERGIES do
			for _, weapon in Loadout.WEAPONS do
				combos += 1
				local label = `{energy.id} + {weapon.id}`
				local kit = Loadout.energyFighter(energy.id)
				local weaponSoul = Loadout.weaponFighter(weapon.id)
				local m1 = Loadout.m1Of(kit, weaponSoul.id)
				expect(m1 == weaponSoul.m1, label):toBeTruthy()
				for index = 1, Constants.COMBO_HITS do
					local sequenceId = Poses.m1Sequence(m1.style, index)
					expect(Poses.SEQUENCES[sequenceId] ~= nil, `{label} {sequenceId}`):toBeTruthy()
				end
				expect(Poses.SEQUENCES[Poses.idleSequence(weaponSoul.id)] ~= nil, `{label} idle`):toBeTruthy()
				expect(#kit.moves, label):toBeGreaterThan(0)
			end
		end
		expect(combos):toBe(25)
	end)

	it("falls back to the defaults for unknown ids", function()
		expect(Loadout.energy("Lightning") == nil):toBeTruthy()
		expect(Loadout.weapon(42) == nil):toBeTruthy()
		expect(Loadout.m1Of(Loadout.energyFighter("Fire"), nil) == Loadout.energyFighter("Fire").m1):toBeTruthy()
		expect(Loadout.weaponFighter("nope").id):toBe(Loadout.weaponFighter(Loadout.DEFAULT_WEAPON).id)
	end)

	it("tally each weapon with a different soul", function()
		local seen: { [string]: boolean } = {}
		for _, weapon in Loadout.WEAPONS do
			expect(seen[weapon.fighterId] == nil, weapon.id):toBeTruthy()
			seen[weapon.fighterId] = true
			expect(Loadout.weaponOfFighter(weapon.fighterId) == weapon, weapon.id):toBeTruthy()
		end
	end)
end)

describe("Profile", function()
	it("starts every soul with Common gear in every slot", function()
		local data = Profile.default()
		for _, weapon in Loadout.WEAPONS do
			expect(data.gear[weapon.id].tier, weapon.id):toBe("Common")
		end
		expect(data.gear[Loadout.ARMOUR_KEY].level):toBe(0)
		expect(data.ascended):toBeFalsy()
	end)

	it("migrates garbage and partial saves without throwing", function()
		for _, raw in { nil, 5, "x", {}, { soulPoints = "lots", gear = 3, elixir = { Enma = "yes" } } } :: { any } do
			local data = Profile.migrate(raw)
			expect(data.version):toBe(Profile.VERSION)
			expect(data.soulPoints):toBe(0)
			expect(Profile.elixirCount(data, Wilds.GODS)):toBe(0)
		end
	end)

	it("keeps valid fields and repairs bad ones", function()
		local data = Profile.migrate({
			energy = "Water",
			weapon = "FerryOar",
			soulPoints = 1234.7,
			ichor = -5,
			ascended = true,
			gear = { FerryOar = { tier = "Legendary", level = 99 }, Jitte = { tier = "Mythic", level = 3 } },
			elixir = { Enma = true, Kukunochi = true },
			receipts = { "a", "b", 7 },
		})
		expect(data.energy):toBe("Water")
		expect(data.weapon):toBe("FerryOar")
		expect(data.soulPoints):toBe(1234)
		expect(data.ichor):toBe(0)
		expect(data.ascended):toBeTruthy()
		expect(data.gear.FerryOar.tier):toBe("Legendary")
		expect(data.gear.FerryOar.level):toBe(Gear.maxLevel("Legendary"))
		expect(Gear.isTier(data.gear.Jitte.tier)):toBeTruthy()
		expect(Profile.elixirCount(data, Wilds.GODS)):toBe(2)
		expect(#data.receipts):toBe(2)
		expect(data.provingMarks):toBe(0)
		expect(Profile.migrate({ provingMarks = 3.9 }).provingMarks):toBe(3)
		expect(Profile.hasReceipt(data, "a")):toBeTruthy()
	end)

	it("forgets the oldest receipts past the memory limit", function()
		local data = Profile.default()
		for index = 1, Profile.RECEIPT_MEMORY + 5 do
			Profile.addReceipt(data, `r{index}`)
		end
		expect(#data.receipts):toBe(Profile.RECEIPT_MEMORY)
		expect(Profile.hasReceipt(data, "r1")):toBeFalsy()
		expect(Profile.hasReceipt(data, `r{Profile.RECEIPT_MEMORY + 5}`)):toBeTruthy()
	end)

	it("expires GODLIKE after its month", function()
		local data = Profile.default()
		data.godlikeUntil = 1000 + 30 * 86400
		expect(Profile.isGodlike(data, 1000)):toBeTruthy()
		expect(Profile.isGodlike(data, 1000 + 31 * 86400)):toBeFalsy()
	end)
end)

describe("Rounds", function()
	it("are two minutes long with a results tail", function()
		expect(Rounds.LENGTH):toBe(120)
		local start = Rounds.startOf(1000)
		expect(Rounds.id(start)):toBe(1000)
		expect(Rounds.id(start + 119.9)):toBe(1000)
		expect(Rounds.id(start + 120)):toBe(1001)
		expect(Rounds.phase(start + 1)):toBe("fight")
		expect(Rounds.phase(start + Rounds.FIGHT + 1)):toBe("results")
		expect(Rounds.remaining(start + 10)):toBeNear(Rounds.FIGHT - 10)
	end)

	it("roll the daily board at UTC midnight", function()
		expect(Rounds.dayKey(0)):toBe(Rounds.dayKey(86399))
		expect(Rounds.dayKey(86399) ~= Rounds.dayKey(86400)):toBeTruthy()
		expect(Rounds.clock(75)):toBe("1:15")
	end)

	it("rank by score, then by user id, and find the Top N", function()
		local ranked = Rounds.rank({
			{ userId = 3, name = "c", score = 5 },
			{ userId = 1, name = "a", score = 9 },
			{ userId = 2, name = "b", score = 5 },
			{ userId = 4, name = "d", score = 0 },
		}, 3)
		expect(#ranked):toBe(3)
		expect(ranked[1].userId):toBe(1)
		expect(ranked[2].userId):toBe(2)
		expect(Rounds.inTop(ranked, 3, 3)):toBeTruthy()
		expect(Rounds.inTop(ranked, 4, 3)):toBeFalsy()
	end)

	it("Ascend from the daily board only with enough kills", function()
		local min = Rounds.ASCEND_MIN_DAILY
		local ranked = {
			{ userId = 1, name = "a", score = min },
			{ userId = 2, name = "b", score = min - 1 },
		}
		expect(Rounds.ascendsDaily(ranked, 1)):toBeTruthy()
		expect(Rounds.ascendsDaily(ranked, 2)):toBeFalsy()
		expect(Rounds.ascendsDaily(ranked, 3)):toBeFalsy()
	end)

	it("cap huge saved currencies instead of wiping them", function()
		local data = Profile.migrate({ soulPoints = 5e9, ichor = -3 })
		expect(data.soulPoints):toBe(Profile.MAX_CURRENCY - 1)
		expect(data.ichor):toBe(0)
	end)

	it("give a Proving Mark only to a clear winner with enough kills", function()
		local min = Rounds.PROVING_MIN_KILLS
		expect(Rounds.earnsMark({ { userId = 1, name = "a", score = min } }, 1)):toBeTruthy()
		expect(Rounds.earnsMark({ { userId = 1, name = "a", score = min - 1 } }, 1)):toBeFalsy()
		expect(Rounds.earnsMark({ { userId = 1, name = "a", score = min } }, 2)):toBeFalsy()
		expect(Rounds.earnsMark({
			{ userId = 1, name = "a", score = min + 1 },
			{ userId = 2, name = "b", score = min + 1 },
		}, 1)):toBeFalsy()
		expect(Rounds.earnsMark({}, 1)):toBeFalsy()
		-- the victim cap means a mark always needs two different victims
		expect(min):toBeGreaterThan(Rounds.SAME_VICTIM_CAP)
	end)

	it("count the same victim only a few times per round", function()
		local tally: { [string]: number } = {}
		for _ = 1, Rounds.SAME_VICTIM_CAP do
			expect(Rounds.creditKill(tally, 1, 2)):toBeTruthy()
		end
		expect(Rounds.creditKill(tally, 1, 2)):toBeFalsy()
		expect(Rounds.creditKill(tally, 1, 3)):toBeTruthy()
		expect(Rounds.creditKill(tally, 2, 1)):toBeTruthy()
		expect(Rounds.creditKill(tally, 4, 4)):toBeFalsy()
	end)
end)

describe("Products", function()
	it("have unique keys, prices and a valid grant", function()
		local keys: { [string]: boolean } = {}
		for _, product in Products.LIST do
			expect(keys[product.key] == nil, product.key):toBeTruthy()
			keys[product.key] = true
			expect(product.robux, product.key):toBeGreaterThan(0)
			expect(Products.get(product.key) == product, product.key):toBeTruthy()
			local grant = product.grant
			if grant.kind == "LegendaryWeapon" then
				expect(Loadout.weapon(grant.weapon) ~= nil, product.key):toBeTruthy()
			elseif grant.kind ~= "LegendaryArmour" then
				expect((grant.amount or 0) > 0, product.key):toBeTruthy()
			end
		end
	end)

	it("sell a Legendary for every weapon", function()
		for _, weapon in Loadout.WEAPONS do
			local found = false
			for _, product in Products.LIST do
				if product.grant.kind == "LegendaryWeapon" and product.grant.weapon == weapon.id then
					found = true
				end
			end
			expect(found, weapon.id):toBeTruthy()
		end
	end)
end)

describe("The six gods", function()
	it("each rule an island and drop a piece of the Elixir", function()
		expect(#Wilds.GODS):toBe(6)
		for _, god in Wilds.GODS do
			local owner = nil
			for _, region in Wilds.REGIONS do
				if region.boss == god then
					owner = region
				end
			end
			expect(owner ~= nil, god):toBeTruthy()
			expect(Wilds.isGod(god), god):toBeTruthy()
		end
		expect(Wilds.isGod(Wilds.MASTER_GOD)):toBeFalsy()
	end)
end)
