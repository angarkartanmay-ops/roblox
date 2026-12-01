--!strict
-- Everything sold for Robux, and the GOLDEN badge. Direct purchases only: every product grants a
-- fixed, listed item. No paid random items (Roblox policy on paid random items).
--
-- `productId` values come from Creator Dashboard > Monetization > Developer Products; leave them 0
-- until created. With an id of 0, ShopService runs the product in MOCK mode inside Studio only
-- (grants without charging) and refuses it in live servers.

export type Grant = {
	kind: "LegendaryWeapon" | "LegendaryArmour" | "Levels" | "SoulPoints" | "Ichor",
	weapon: string?, -- LegendaryWeapon: the weapon type id
	amount: number?, -- Levels / SoulPoints / Ichor
}

export type Product = {
	key: string,
	name: string,
	blurb: string,
	robux: number, -- the price to set on the dashboard (display only; Roblox charges what it has)
	productId: number,
	grant: Grant,
}

local Products = {}

Products.LIST = {
	{
		key = "LegendaryWagasa",
		name = "Legendary War Umbrella",
		blurb = "3.5× damage (1.9× in Far Shore PvP), levels to +15, gold flame trail.",
		robux = 799,
		productId = 0,
		grant = { kind = "LegendaryWeapon", weapon = "Wagasa" },
	},
	{
		key = "LegendaryTaikoBachi",
		name = "Legendary Twin Drumsticks",
		blurb = "3.5× damage (1.9× in Far Shore PvP), levels to +15, gold flame trail.",
		robux = 799,
		productId = 0,
		grant = { kind = "LegendaryWeapon", weapon = "TaikoBachi" },
	},
	{
		key = "LegendaryStoneBracer",
		name = "Legendary Stone Gauntlets",
		blurb = "3.5× damage (1.9× in Far Shore PvP), levels to +15, gold flame trail.",
		robux = 799,
		productId = 0,
		grant = { kind = "LegendaryWeapon", weapon = "StoneBracer" },
	},
	{
		key = "LegendaryJitte",
		name = "Legendary Iron Jitte",
		blurb = "3.5× damage (1.9× in Far Shore PvP), levels to +15, gold flame trail.",
		robux = 799,
		productId = 0,
		grant = { kind = "LegendaryWeapon", weapon = "Jitte" },
	},
	{
		key = "LegendaryFerryOar",
		name = "Legendary Ferry Oar",
		blurb = "3.5× damage (1.9× in Far Shore PvP), levels to +15, gold flame trail.",
		robux = 799,
		productId = 0,
		grant = { kind = "LegendaryWeapon", weapon = "FerryOar" },
	},
	{
		key = "LegendaryArmour",
		name = "Legendary Godrobe",
		blurb = "42% damage reduction (21% in Far Shore PvP), +120 health, levels to +15.",
		robux = 699,
		productId = 0,
		grant = { kind = "LegendaryArmour" },
	},
	{
		key = "Levels1",
		name = "Forge Surge ×1",
		blurb = "+1 level on your equipped weapon, no cost.",
		robux = 49,
		productId = 0,
		grant = { kind = "Levels", amount = 1 },
	},
	{
		key = "Levels5",
		name = "Forge Surge ×5",
		blurb = "+5 levels on your equipped weapon, no cost.",
		robux = 199,
		productId = 0,
		grant = { kind = "Levels", amount = 5 },
	},
	{
		key = "Soul2500",
		name = "2,500 Soul Points",
		blurb = "Spend at the Forge.",
		robux = 99,
		productId = 0,
		grant = { kind = "SoulPoints", amount = 2500 },
	},
	{
		key = "Ichor25",
		name = "25 Ichor",
		blurb = "God-blood for tier-ups and high levels.",
		robux = 149,
		productId = 0,
		grant = { kind = "Ichor", amount = 25 },
	},
} :: { Product }

-- The GOLDEN achievement badge (Creator Dashboard > Badges). 0 = not created yet: the profile flag
-- is still saved, only the Roblox badge is skipped.
Products.GOLDEN_BADGE_ID = 0

local byKey: { [string]: Product } = {}
local byId: { [number]: Product } = {}
for _, product in Products.LIST do
	byKey[product.key] = product
	if product.productId ~= 0 then
		byId[product.productId] = product
	end
end

function Products.get(key: unknown): Product?
	return if type(key) == "string" then byKey[key] else nil
end

function Products.byProductId(id: number): Product?
	return byId[id]
end

return Products
