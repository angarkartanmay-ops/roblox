--!strict
-- The Arsenal (B, or the ARSENAL button): the loadout, the Forge and the Shop in one window.
--   TAO      pick the Energy: the phase whose abilities 1-4 and ultimate you fight with
--   WEAPONS  pick a weapon type (it sets the M1 chain) and forge it: levels for Soul Points (and
--            Ichor from +5), tier-ups Common -> Rare -> Epic for Ichor. Legendary is Shop-only.
--   ARMOUR   the Godrobe: damage reduction and health, forged the same way
--   SHOP     Robux: Legendary weapons and armour, Forge Surges, Soul Points and Ichor
-- Every button only sends a request; the server checks prices and pushes the new profile back.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Gear = require(ReplicatedStorage.Shared.Gear)
local Loadout = require(ReplicatedStorage.Shared.Loadout)
local Phases = require(ReplicatedStorage.Shared.Phases)
local Products = require(ReplicatedStorage.Shared.Products)
local Soul = require("../Lib/Soul")
local UiKit = require("../Lib/UiKit")
local LeaderboardController = require("./LeaderboardController")
local SelectController = require("./SelectController")

local ArsenalController = {}

local localPlayer = Players.LocalPlayer
local GOLD = Color3.fromRGB(255, 205, 120)

type Tab = "tao" | "weapons" | "armour" | "shop"

local window: Frame
local body: ScrollingFrame
local header: TextLabel
local currentTab: Tab = "weapons"
local tabButtons: { [string]: TextButton } = {}

local function tierColor(tier: string): Color3
	local rgb = Gear.TIER_COLORS[tier] or Gear.TIER_COLORS.Common
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function clear()
	for _, child in body:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function card(order: number, height: number, accent: Color3): Frame
	local frame = UiKit.new("Frame", {
		Name = `Card{order}`,
		LayoutOrder = order,
		Size = UDim2.new(1, -10, 0, height),
		BackgroundColor3 = UiKit.PANEL_ALT,
		BorderSizePixel = 0,
		Parent = body,
	})
	UiKit.corner(10).Parent = frame
	UiKit.stroke(accent, 2, 0.2).Parent = frame
	return frame
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local base: { [string]: any } = { TextXAlignment = Enum.TextXAlignment.Left, RichText = true, Parent = parent }
	for key, value in props do
		base[key] = value
	end
	return UiKit.label(base)
end

local function action(parent: Instance, label: string, x: number, width: number, enabled: boolean, onClick: () -> ())
	local b = UiKit.button({
		Text = label,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, x, 0.5, 0),
		Size = UDim2.fromOffset(width, 44),
		TextSize = 15,
		TextWrapped = true,
		BackgroundColor3 = if enabled then UiKit.SLOT else UiKit.OUTLINE,
		AutoButtonColor = enabled,
		Parent = parent,
	})
	b.Activated:Connect(function()
		if enabled then
			onClick()
		end
	end)
	return b
end

local function costText(cost: Gear.Cost): string
	if cost.ichor > 0 then
		return `{cost.soulPoints} ◆ + {cost.ichor} ✦`
	end
	return `{cost.soulPoints} ◆`
end

-- The Forge buttons for one gear key: [FORGE +1] and [TIER UP] or the Legendary hint.
local function forgeButtons(row: Frame, key: string, item: Gear.Item, profile: { [string]: any })
	local soul, ichor = profile.soulPoints or 0, profile.ichor or 0
	local cost = Gear.upgradeCost(item)
	if cost then
		action(row, `FORGE +1\n{costText(cost)}`, -12, 150, Gear.canAfford(cost, soul, ichor), function()
			Soul.request("upgrade", key)
		end)
	else
		action(row, "MAX LEVEL", -12, 150, false, function() end)
	end
	local tierCost = Gear.tierUpCost(item)
	local nextTier = Gear.nextEarnableTier(item.tier)
	if tierCost and nextTier then
		action(
			row,
			`TO {string.upper(nextTier)}\n{costText(tierCost)}`,
			-170,
			150,
			Gear.canAfford(tierCost, soul, ichor),
			function()
				Soul.request("tierUp", key)
			end
		)
	elseif nextTier then
		action(row, `TO {string.upper(nextTier)}\nreach +{Gear.maxLevel(item.tier)}`, -170, 150, false, function() end)
	elseif item.tier == "Epic" then
		action(row, "LEGENDARY\nin the Shop", -170, 150, true, function()
			currentTab = "shop"
			ArsenalController.refresh()
		end)
	end
end

local function itemLine(item: Gear.Item): string
	local rgb = Gear.TIER_COLORS[item.tier] or Gear.TIER_COLORS.Common
	return string.format(
		'<font color="#%02X%02X%02X"><b>%s</b></font>',
		rgb[1],
		rgb[2],
		rgb[3],
		string.upper(Gear.label(item))
	)
end

local function showWeapons(profile: { [string]: any })
	for index, weapon in Loadout.WEAPONS do
		local item: Gear.Item = (profile.gear or {})[weapon.id] or { tier = "Common", level = 0 }
		local equipped = profile.weapon == weapon.id
		local row = card(index, 96, if equipped then GOLD else tierColor(item.tier))
		text(row, {
			Position = UDim2.fromOffset(14, 6),
			Size = UDim2.new(1, -360, 0, 28),
			Text = `{weapon.name}  {itemLine(item)}`,
			Font = UiKit.HEAVY_FONT,
			TextSize = 20,
		})
		text(row, {
			Position = UDim2.fromOffset(14, 34),
			Size = UDim2.new(1, -360, 0, 20),
			Text = string.format(
				"%.2f× damage (%.2f× PvP)  ·  %s",
				Gear.weaponPower(item),
				Gear.rankedPower(Gear.weaponPower(item)),
				weapon.blurb
			),
			TextSize = 14,
			TextColor3 = UiKit.INK_DIM,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local equip = UiKit.button({
			Text = if equipped then "EQUIPPED" else "EQUIP",
			Position = UDim2.fromOffset(14, 58),
			Size = UDim2.fromOffset(110, 32),
			TextSize = 15,
			BackgroundColor3 = if equipped then UiKit.LACQUER else UiKit.SLOT,
			Parent = row,
		})
		equip.Activated:Connect(function()
			if not equipped then
				Soul.request("equipWeapon", weapon.id)
			end
		end)
		forgeButtons(row, weapon.id, item, profile)
	end
end

local function showArmour(profile: { [string]: any })
	local item: Gear.Item = (profile.gear or {})[Loadout.ARMOUR_KEY] or { tier = "Common", level = 0 }
	local row = card(1, 110, tierColor(item.tier))
	text(row, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -360, 0, 28),
		Text = `Godrobe  {itemLine(item)}`,
		Font = UiKit.HEAVY_FONT,
		TextSize = 20,
	})
	text(row, {
		Position = UDim2.fromOffset(14, 40),
		Size = UDim2.new(1, -360, 0, 60),
		Text = string.format(
			"%d%% less damage taken (%d%% in Far Shore PvP)\n+%d max health",
			math.floor(Gear.armourReduction(item) * 100 + 0.5),
			math.floor(Gear.rankedArmour(Gear.armourReduction(item)) * 100 + 0.5),
			Gear.armourHealth(item)
		),
		TextSize = 16,
		TextColor3 = UiKit.INK_DIM,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	forgeButtons(row, Loadout.ARMOUR_KEY, item, profile)
	local note = card(2, 70, UiKit.OUTLINE)
	text(note, {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -28, 1, 0),
		Text = "Armour is always worn. Legendary Godrobe: 42% reduction and +120 health before levels (Shop).",
		TextSize = 15,
		TextWrapped = true,
		TextColor3 = UiKit.INK_DIM,
	})
end

local function showTao(profile: { [string]: any })
	for index, energy in Loadout.ENERGIES do
		local equipped = profile.energy == energy.id
		local color = Phases.color(energy.id, true)
		local row = card(index, 72, if equipped then GOLD else color)
		local info = Phases.INFO[energy.id]
		text(row, {
			Position = UDim2.fromOffset(14, 6),
			Size = UDim2.new(1, -170, 0, 30),
			Text = `{if info then info.glyph .. "  " else ""}{energy.name}`,
			Font = UiKit.HEAVY_FONT,
			TextSize = 22,
			TextColor3 = color,
		})
		text(row, {
			Position = UDim2.fromOffset(14, 38),
			Size = UDim2.new(1, -170, 0, 24),
			Text = energy.blurb,
			TextSize = 15,
			TextColor3 = UiKit.INK_DIM,
		})
		action(row, if equipped then "CHANNELLED" else "CHANNEL", -12, 140, not equipped, function()
			Soul.request("equipEnergy", energy.id)
		end)
	end
	local note = card(10, 54, UiKit.OUTLINE)
	text(note, {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -28, 1, 0),
		Text = "Your Tao sets abilities 1-4 and the ultimate. Your weapon sets the M1 chain. Mix them freely.",
		TextSize = 15,
		TextWrapped = true,
		TextColor3 = UiKit.INK_DIM,
	})
end

local function showShop(_profile: { [string]: any })
	for index, product in Products.LIST do
		local legendary = product.grant.kind == "LegendaryWeapon" or product.grant.kind == "LegendaryArmour"
		local row = card(index, 70, if legendary then GOLD else UiKit.OUTLINE)
		text(row, {
			Position = UDim2.fromOffset(14, 6),
			Size = UDim2.new(1, -180, 0, 28),
			Text = product.name,
			Font = UiKit.HEAVY_FONT,
			TextSize = 20,
			TextColor3 = if legendary then GOLD else UiKit.PAPER,
		})
		text(row, {
			Position = UDim2.fromOffset(14, 36),
			Size = UDim2.new(1, -180, 0, 22),
			Text = product.blurb,
			TextSize = 14,
			TextColor3 = UiKit.INK_DIM,
		})
		-- a product without a real id cannot be bought on a live server: say so instead of a dead button
		local onSale = product.productId ~= 0 or RunService:IsStudio()
		action(row, if onSale then `R$ {product.robux}` else "SOON", -12, 140, onSale, function()
			Soul.request("buy", product.key)
		end)
	end
end

function ArsenalController.refresh()
	if not window.Visible then
		return
	end
	clear()
	local profile: { [string]: any } = Soul.profile or {}
	header.Text = string.format(
		'<font color="#9BE3FF">◆ %d Soul Points</font>     <font color="#FF8A8A">✦ %d Ichor</font>',
		profile.soulPoints or 0,
		profile.ichor or 0
	)
	if currentTab == "weapons" then
		showWeapons(profile)
	elseif currentTab == "armour" then
		showArmour(profile)
	elseif currentTab == "tao" then
		showTao(profile)
	else
		showShop(profile)
	end
	for tab, button in tabButtons do
		button.BackgroundColor3 = if tab == currentTab then UiKit.LACQUER else UiKit.SLOT
	end
end

function ArsenalController.toggle()
	window.Visible = not window.Visible
	ArsenalController.refresh()
	-- a gamepad drives menus by selection: put it on the first button so the D-pad can move from there
	local GuiService = game:GetService("GuiService")
	if window.Visible and UserInputService:GetLastInputType().Name:match("^Gamepad") then
		for _, item in window:GetDescendants() do
			if item:IsA("GuiButton") and item.Visible then
				GuiService.SelectedObject = item
				break
			end
		end
	elseif not window.Visible and GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(window) then
		GuiService.SelectedObject = nil
	end
end

function ArsenalController.init(_self: any)
	local _gui, root = UiKit.screen("Arsenal", 13, localPlayer:WaitForChild("PlayerGui"))
	window = UiKit.panel({
		Name = "ArsenalWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(760, 560),
		Visible = false,
		Parent = root,
	})
	UiKit.fitModal(window, Vector2.new(760, 560))
	UiKit.trackModal(window)
	local title = UiKit.label({
		Name = "Title",
		Position = UDim2.fromOffset(20, 8),
		Size = UDim2.fromOffset(300, 44),
		Text = "ARSENAL",
		Font = UiKit.TITLE_FONT,
		TextSize = 38,
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = title
	header = UiKit.label({
		Name = "Currency",
		Position = UDim2.fromOffset(220, 12),
		Size = UDim2.new(1, -300, 0, 36),
		RichText = true,
		Font = UiKit.HEAVY_FONT,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = window,
	})
	local close = UiKit.button({
		Name = "Close",
		Text = "X",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 10),
		Size = UDim2.fromOffset(44, 44),
		Parent = window,
	})
	close.Activated:Connect(function()
		window.Visible = false
	end)
	local tabs: { { string } } =
		{ { "tao", "TAO" }, { "weapons", "WEAPONS" }, { "armour", "ARMOUR" }, { "shop", "SHOP" } }
	for index, pair in tabs do
		local key = pair[1]
		local b = UiKit.button({
			Name = `Tab_{key}`,
			Text = pair[2],
			Position = UDim2.fromOffset(20 + (index - 1) * 182, 60),
			Size = UDim2.fromOffset(174, 44),
			TextSize = 18,
			Parent = window,
		})
		b.Activated:Connect(function()
			currentTab = key :: Tab
			ArsenalController.refresh()
		end)
		tabButtons[key] = b
	end
	body = UiKit.new("ScrollingFrame", {
		Name = "Body",
		Position = UDim2.fromOffset(16, 114),
		Size = UDim2.new(1, -32, 1, -130),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = window,
	})
	local bodyLayout = UiKit.list(Enum.FillDirection.Vertical, 8)
	bodyLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	bodyLayout.Parent = body
end

function ArsenalController.start(_self: any)
	Soul.onProfile(ArsenalController.refresh)
	LeaderboardController.onArsenalButton(ArsenalController.toggle)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.DPadRight then
			ArsenalController.toggle()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.5)
			if SelectController.overlayOpen() and window.Visible then
				window.Visible = false
			end
		end
	end)
end

return ArsenalController
