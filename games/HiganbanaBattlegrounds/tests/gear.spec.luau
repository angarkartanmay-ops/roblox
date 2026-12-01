--!strict
-- Gear: tiers climb, levels climb, armour is capped, Forge prices only rise, and Legendary is never
-- earnable (the Forge stops at Epic; only the Shop sells Legendary).

local Harness = require("./harness")
local Gear = require("../src/shared/Gear")
local Products = require("../src/shared/Products")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("Gear tiers", function()
	it("rank Common < Rare < Epic < Legendary in power, reduction and health", function()
		for index = 2, #Gear.TIERS do
			local lower, higher = Gear.TIERS[index - 1], Gear.TIERS[index]
			local a: Gear.Item = { tier = lower, level = 0 }
			local b: Gear.Item = { tier = higher, level = 0 }
			expect(Gear.weaponPower(b), higher):toBeGreaterThan(Gear.weaponPower(a))
			expect(Gear.armourReduction(b), higher):toBeGreaterThan(Gear.armourReduction(a))
			expect(Gear.armourHealth(b) >= Gear.armourHealth(a), higher):toBeTruthy()
			expect(Gear.better(b, a), higher):toBeTruthy()
		end
	end)

	it("keep Legendary clearly above a maxed Epic", function()
		local epic: Gear.Item = { tier = "Epic", level = Gear.maxLevel("Epic") }
		local legendary: Gear.Item = { tier = "Legendary", level = 0 }
		expect(Gear.weaponPower(legendary)):toBeGreaterThan(Gear.weaponPower(epic) * 1.1)
	end)

	it("cap armour reduction so every fight can end", function()
		local maxed: Gear.Item = { tier = "Legendary", level = Gear.maxLevel("Legendary") }
		expect(Gear.armourReduction(maxed)):toBeAtMost(Gear.ARMOUR_CAP)
		expect(Gear.ARMOUR_CAP):toBeAtMost(0.6)
	end)

	it("soften in the ranked arena but keep the tier order", function()
		local previous = 0
		for _, tier in Gear.TIERS do
			local ranked = Gear.rankedPower(Gear.weaponPower({ tier = tier, level = 0 }))
			expect(ranked, tier):toBeGreaterThan(previous)
			previous = ranked
		end
		expect(Gear.rankedPower(1)):toBe(1)
		local legendary = Gear.rankedPower(Gear.weaponPower({ tier = "Legendary", level = 0 }))
		expect(legendary):toBeAtMost(2)
		local maxed = Gear.rankedPower(Gear.weaponPower({ tier = "Legendary", level = Gear.maxLevel("Legendary") }))
		expect(maxed):toBeAtMost(2.7)
		local armour = Gear.armourReduction({ tier = "Legendary", level = Gear.maxLevel("Legendary") })
		expect(Gear.rankedArmour(armour)):toBeAtMost(Gear.ARMOUR_CAP / 2)
	end)

	it("treat missing gear as bare Common", function()
		expect(Gear.weaponPower(nil)):toBe(1)
		expect(Gear.armourReduction(nil)):toBe(0)
		expect(Gear.armourHealth(nil)):toBe(0)
	end)

	it("validate tier names at the edge", function()
		expect(Gear.isTier("Epic")):toBeTruthy()
		expect(Gear.isTier("Mythic")):toBeFalsy()
		expect(Gear.isTier(3)):toBeFalsy()
	end)
end)

describe("Gear levels and the Forge", function()
	it("add power with every level and clamp at max", function()
		for _, tier in Gear.TIERS do
			local previous = 0
			for level = 0, Gear.maxLevel(tier) do
				local power = Gear.weaponPower({ tier = tier, level = level })
				expect(power, `{tier} +{level}`):toBeGreaterThan(previous)
				previous = power
			end
			local over = Gear.weaponPower({ tier = tier, level = Gear.maxLevel(tier) + 20 })
			expect(over, tier):toBeNear(previous)
		end
	end)

	it("charge more for every next level, and Ichor from +5", function()
		for _, tier in Gear.TIERS do
			local previous = 0
			for level = 0, Gear.maxLevel(tier) - 1 do
				local cost = Gear.upgradeCost({ tier = tier, level = level })
				expect(cost ~= nil, `{tier} +{level}`):toBeTruthy()
				if cost then
					expect(cost.soulPoints, `{tier} +{level}`):toBeGreaterThan(previous)
					previous = cost.soulPoints
					if level >= Gear.ICHOR_FROM_LEVEL then
						expect(cost.ichor, `{tier} +{level} ichor`):toBeGreaterThan(0)
					else
						expect(cost.ichor, `{tier} +{level} ichor`):toBe(0)
					end
				end
			end
			expect(Gear.upgradeCost({ tier = tier, level = Gear.maxLevel(tier) }) == nil, tier):toBeTruthy()
		end
	end)

	it("tier up only from a maxed Common or Rare", function()
		expect(Gear.tierUpCost({ tier = "Common", level = 3 }) == nil):toBeTruthy()
		expect(Gear.tierUpCost({ tier = "Common", level = Gear.maxLevel("Common") }) ~= nil):toBeTruthy()
		expect(Gear.tierUpCost({ tier = "Rare", level = Gear.maxLevel("Rare") }) ~= nil):toBeTruthy()
		expect(Gear.tierUpCost({ tier = "Epic", level = Gear.maxLevel("Epic") }) == nil):toBeTruthy()
		expect(Gear.tierUpCost({ tier = "Legendary", level = Gear.maxLevel("Legendary") }) == nil):toBeTruthy()
	end)

	it("never lets the Forge reach Legendary", function()
		for _, tier in Gear.TIERS do
			expect(Gear.nextEarnableTier(tier) ~= "Legendary", tier):toBeTruthy()
		end
		expect(Gear.TIER_UP.Epic == nil):toBeTruthy()
	end)

	it("checks both currencies before a purchase", function()
		local cost: Gear.Cost = { soulPoints = 100, ichor = 2 }
		expect(Gear.canAfford(cost, 100, 2)):toBeTruthy()
		expect(Gear.canAfford(cost, 99, 5)):toBeFalsy()
		expect(Gear.canAfford(cost, 500, 1)):toBeFalsy()
	end)

	it("adds bought levels up to max only", function()
		local item = Gear.addLevels({ tier = "Rare", level = 8 }, 5)
		expect(item.level):toBe(Gear.maxLevel("Rare"))
		expect(item.tier):toBe("Rare")
		expect(Gear.label({ tier = "Epic", level = 7 })):toBe("Epic +7")
		expect(Gear.label({ tier = "Rare", level = 0 })):toBe("Rare")
	end)
end)

describe("Gear and the Shop", function()
	it("sells Legendary as the only way to get it", function()
		local legendary = 0
		for _, product in Products.LIST do
			if product.grant.kind == "LegendaryWeapon" or product.grant.kind == "LegendaryArmour" then
				legendary += 1
			end
		end
		expect(legendary):toBe(6)
	end)
end)
