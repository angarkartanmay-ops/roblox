--!strict
-- Robux: developer products from Products.luau. Direct purchases only. ProcessReceipt is
-- idempotent: every granted purchase id is stored in the profile and saved before Roblox is told
-- PurchaseGranted, so a retried receipt never grants twice.
--
-- Products whose productId is still 0 run in MOCK mode in Studio (grant without charging, logged)
-- and are refused in live servers.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Gear = require(ReplicatedStorage.Shared.Gear)
local Loadout = require(ReplicatedStorage.Shared.Loadout)
local Products = require(ReplicatedStorage.Shared.Products)
local Profile = require(ReplicatedStorage.Shared.Profile)
local Analytics = require("../Lib/Analytics")
local Net = require("../Lib/Net")
local DataService = require("./DataService")
local FighterService = require("./FighterService")
local StatsService = require("./StatsService")

type Product = Products.Product

local ShopService = {}

local GOLD = Color3.fromRGB(255, 205, 120)
local MAXED_LEVEL_REFUND = 1500 -- Soul Points per level when a Forge Surge lands on a maxed weapon

-- Apply a product's grant to a loaded profile. Pure on the data; returns a toast.
local function grant(data: Profile.Data, product: Product): string
	local g = product.grant
	if g.kind == "LegendaryWeapon" then
		local key = g.weapon or Loadout.DEFAULT_WEAPON
		local item = data.gear[key]
		if item and item.tier == "Legendary" then
			data.gear[key] = Gear.addLevels(item, 3)
			return `{product.name} again: +3 levels instead.`
		end
		data.gear[key] = { tier = "Legendary", level = 0 }
		data.weapon = key
		return `{product.name} is yours, and equipped.`
	elseif g.kind == "LegendaryArmour" then
		local item = data.gear[Loadout.ARMOUR_KEY]
		if item and item.tier == "Legendary" then
			data.gear[Loadout.ARMOUR_KEY] = Gear.addLevels(item, 3)
			return `{product.name} again: +3 levels instead.`
		end
		data.gear[Loadout.ARMOUR_KEY] = { tier = "Legendary", level = 0 }
		return `{product.name} is yours.`
	elseif g.kind == "Levels" then
		local amount = g.amount or 1
		local key = data.weapon
		local item: Gear.Item = data.gear[key] or { tier = "Common", level = 0 }
		local after = Gear.addLevels(item, amount)
		local wasted = amount - (after.level - item.level)
		data.gear[key] = after
		if wasted > 0 then
			data.soulPoints += wasted * MAXED_LEVEL_REFUND
			return `Forge Surge: {Gear.label(after)}. {wasted} level(s) past max became Soul Points.`
		end
		return `Forge Surge: {Gear.label(after)}.`
	elseif g.kind == "SoulPoints" then
		data.soulPoints += g.amount or 0
		return `+{g.amount or 0} Soul Points.`
	elseif g.kind == "Ichor" then
		data.ichor += g.amount or 0
		return `+{g.amount or 0} Ichor.`
	end
	return "Purchase received."
end
ShopService.grant = grant

-- Grants once per purchase id. Returns whether the grant is saved (the only time Roblox may be told
-- PurchaseGranted). A grant whose save failed stays in memory with its receipt, so the retried
-- receipt only re-attempts the save instead of granting twice.
local function deliver(player: Player, product: Product, purchaseId: string): boolean
	local data = DataService.get(player)
	if not data then
		return false
	end
	if Profile.hasReceipt(data, purchaseId) then
		return DataService.flush(player)
	end
	local message = ""
	DataService.update(player, function(d)
		message = grant(d, product)
		Profile.addReceipt(d, purchaseId)
	end)
	local saved = DataService.flush(player)
	local after = DataService.get(player)
	local amount = product.grant.amount or 0
	local iap = Enum.AnalyticsEconomyTransactionType.IAP
	if after and product.grant.kind == "SoulPoints" then
		Analytics.economy(player, true, "SoulPoints", amount, after.soulPoints, iap, product.key)
	elseif after and product.grant.kind == "Ichor" then
		Analytics.economy(player, true, "Ichor", amount, after.ichor, iap, product.key)
	end
	StatsService.toast(player, message)
	if product.grant.kind == "LegendaryWeapon" or product.grant.kind == "LegendaryArmour" then
		StatsService.announce(`{player.DisplayName} now wields the {product.name}!`, GOLD)
	end
	-- a Legendary weapon changes the weapon type: respawn-free retier only works for the same type
	local entity = player.Character
	if entity and product.grant.kind == "LegendaryWeapon" then
		local humanoid = entity:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and entity:GetAttribute("WeaponStyle") ~= nil then
			local weapon = Loadout.weapon(product.grant.weapon)
			if weapon and entity:GetAttribute("WeaponStyle") ~= weapon.fighterId then
				task.spawn(function()
					pcall(function()
						player:LoadCharacterAsync()
					end)
				end)
				return saved
			end
		end
	end
	FighterService.refreshGear(player)
	return saved
end

local mockCounter = 0

local function onBuy(player: Player, key: unknown)
	local product = Products.get(key)
	if not product then
		return
	end
	if product.productId == 0 then
		if RunService:IsStudio() then
			mockCounter += 1
			warn(`[Shop] MOCK purchase of {product.key} (productId is 0; Studio only, no Robux charged)`)
			deliver(player, product, `mock-{player.UserId}-{os.time()}-{mockCounter}`)
		else
			StatsService.toast(player, "This item is not on sale yet.")
		end
		return
	end
	if not DataService.isPersistent(player) then
		StatsService.toast(player, "The shop is closed for you this session: your soul could not be saved. Rejoin.")
		return
	end
	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, product.productId)
	end)
	if not ok then
		warn(`[Shop] prompt failed: {err}`)
	end
end

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local product = Products.byProductId(info.ProductId)
	if not product then
		warn(`[Shop] receipt for unknown product {info.ProductId}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not DataService.waitFor(player, 20) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not DataService.isPersistent(player) then
		-- never take Robux for something that cannot be saved (MEMORY mode, or this soul failed to load)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local ok, delivered = pcall(deliver, player, product, tostring(info.PurchaseId))
	if ok and delivered then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function ShopService.start(_self: any)
	MarketplaceService.ProcessReceipt = processReceipt
	Net.Request.OnServerEvent:Connect(function(player, action, key)
		if action ~= "buy" then
			return
		end
		if not Net.allowRequest(player, 3) then
			return
		end
		onBuy(player, key)
	end)
end

return ShopService
