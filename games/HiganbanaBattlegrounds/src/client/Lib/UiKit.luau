--!strict
-- Small helpers for building UI in code with a consistent look.

local UiKit = {}

UiKit.INK = Color3.fromRGB(14, 16, 24)
UiKit.INK_SOFT = Color3.fromRGB(28, 31, 44)
UiKit.PAPER = Color3.fromRGB(244, 236, 220)
UiKit.GOLD = Color3.fromRGB(255, 205, 110)
UiKit.RED = Color3.fromRGB(235, 70, 60)
UiKit.TEAL = Color3.fromRGB(60, 240, 225)

-- design/ui.json theme: lacquer-black panels, bone-white ink, gold trim.
UiKit.PANEL = Color3.fromHex("#1B1A1F")
UiKit.PANEL_ALT = Color3.fromHex("#26232B")
UiKit.SLOT = Color3.fromHex("#2F2B33")
UiKit.OUTLINE = Color3.fromHex("#0F0E12")
UiKit.CREAM = Color3.fromHex("#E8E1D2")
UiKit.INK_LIGHT = Color3.fromHex("#E8E1D2")
UiKit.INK_DIM = Color3.fromHex("#B9B1A2")
UiKit.TRIM = Color3.fromHex("#C99A3B")
UiKit.LACQUER = Color3.fromHex("#C21F2E")
UiKit.GREY = Color3.fromHex("#8C8A93")
UiKit.HEALTH = Color3.fromHex("#7FBF6A")
UiKit.KI = Color3.fromHex("#E0303E")
UiKit.GUARD = Color3.fromHex("#C99A3B")

-- Relation colours (ui.json palette: overcome, resisted, feeding, drawing).
UiKit.RELATION = {
	Overcome = Color3.fromHex("#E0303E"),
	Resisted = Color3.fromHex("#8C8A93"),
	Feeding = Color3.fromHex("#4AA860"),
	Drawing = Color3.fromHex("#C21F2E"),
	Neutral = Color3.fromHex("#E8E1D2"),
} :: { [string]: Color3 }

-- Every screen is laid out at this reference size and scaled to the viewport with a UIScale.
UiKit.REFERENCE = Vector2.new(1280, 720)

UiKit.TITLE_FONT = Enum.Font.Bangers
UiKit.BODY_FONT = Enum.Font.BuilderSansBold
UiKit.HEAVY_FONT = Enum.Font.BuilderSansExtraBold

function UiKit.color(rgb: { number }): Color3
	return Color3.new(rgb[1], rgb[2], rgb[3])
end

-- Create an instance, set properties, parent children, then parent it last.
function UiKit.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local instance = Instance.new(className)
	local parent = nil
	if props then
		for key, value in props do
			if key == "Parent" then
				parent = value
			else
				(instance :: any)[key] = value
			end
		end
	end
	if children then
		for _, child in children do
			child.Parent = instance
		end
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function UiKit.corner(radius: number?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or 10)
	return corner
end

function UiKit.stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Color3.new(0, 0, 0)
	stroke.Thickness = thickness or 2
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return stroke
end

-- A contextual stroke outlines the glyphs even when the text itself is transparent, so a hidden
-- label would still draw its outline (a black smudge of "Label"). This stroke follows its text's
-- TextTransparency wherever it is parented.
function UiKit.textStroke(color: Color3?, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Color3.new(0, 0, 0)
	stroke.Thickness = thickness or 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	local follow: RBXScriptConnection? = nil
	local function bind()
		if follow then
			follow:Disconnect()
			follow = nil
		end
		local parent = stroke.Parent
		if parent and (parent:IsA("TextLabel") or parent:IsA("TextButton") or parent:IsA("TextBox")) then
			local text = parent :: any
			local function sync()
				stroke.Transparency = text.TextTransparency
			end
			sync()
			follow = text:GetPropertyChangedSignal("TextTransparency"):Connect(sync)
		end
	end
	stroke:GetPropertyChangedSignal("Parent"):Connect(bind)
	return stroke
end

function UiKit.padding(all: number): UIPadding
	local padding = Instance.new("UIPadding")
	local value = UDim.new(0, all)
	padding.PaddingTop = value
	padding.PaddingBottom = value
	padding.PaddingLeft = value
	padding.PaddingRight = value
	return padding
end

function UiKit.list(direction: Enum.FillDirection, gap: number, align: Enum.HorizontalAlignment?): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.Padding = UDim.new(0, gap)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = align or Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	return layout
end

function UiKit.gradient(top: Color3, bottom: Color3, rotation: number?): UIGradient
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(top, bottom)
	gradient.Rotation = rotation or 90
	return gradient
end

function UiKit.label(props: { [string]: any }): TextLabel
	local base = {
		BackgroundTransparency = 1,
		Font = UiKit.BODY_FONT,
		Text = "",
		TextColor3 = UiKit.PAPER,
		TextSize = 18,
	}
	for key, value in props do
		base[key] = value
	end
	return UiKit.new("TextLabel", base)
end

-- Safe areas. A phone has a notch, rounded corners and a home bar ("device") and Roblox draws its
-- own buttons along the top ("core", which also excludes the top bar). HUD screens sit in the
-- device area, menus in the core area, so nothing hides under the notch or Roblox's buttons.
export type SafeMode = "device" | "core"

local INSETS: { [string]: Enum.ScreenInsets } = {
	device = Enum.ScreenInsets.DeviceSafeInsets,
	core = Enum.ScreenInsets.CoreUISafeInsets,
}

-- Studio phone check: Workspace attribute `DebugViewport` (Vector2) is the screen every layout is
-- built for, with these insets (an iPhone in landscape); `DebugTouch` (boolean) forces the touch
-- layout. Live servers ignore both.
UiKit.DEBUG_INSETS = table.freeze({ left = 47, right = 47, top = 44, bottom = 21 })

local probes: { [string]: ScreenGui } = {}

-- A hidden, empty ScreenGui per inset mode: its AbsoluteSize is that safe area's size.
local function probe(mode: SafeMode): ScreenGui?
	local existing = probes[mode]
	if existing and existing.Parent then
		return existing
	end
	local player = game:GetService("Players").LocalPlayer
	local playerGui = if player then player:FindFirstChildOfClass("PlayerGui") else nil
	if not playerGui then
		return nil
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = `SafeAreaProbe_{mode}`
	gui.ResetOnSpawn = false
	gui.ScreenInsets = INSETS[mode]
	gui.Parent = playerGui
	probes[mode] = gui
	return gui
end

local function debugViewport(): Vector2?
	if game:GetService("RunService"):IsStudio() then
		local override = game:GetService("Workspace"):GetAttribute("DebugViewport")
		if typeof(override) == "Vector2" then
			return override
		end
	end
	return nil
end

-- The whole screen.
function UiKit.viewport(): Vector2
	local override = debugViewport()
	if override then
		return override
	end
	local camera = game:GetService("Workspace").CurrentCamera
	return if camera then camera.ViewportSize else UiKit.REFERENCE
end

-- The size of a safe area (what a ScreenGui with that mode's ScreenInsets can draw in).
function UiKit.area(mode: SafeMode?): Vector2
	local which: SafeMode = mode or "device"
	local override = debugViewport()
	if override then
		local i = UiKit.DEBUG_INSETS
		local top = if which == "core" then i.top else 0
		return Vector2.new(override.X - i.left - i.right, override.Y - top - i.bottom)
	end
	local gui = probe(which)
	if gui and gui.AbsoluteSize.X > 0 then
		return gui.AbsoluteSize
	end
	return UiKit.viewport()
end

-- Give a ScreenGui a safe area (replaces IgnoreGuiInset).
function UiKit.safe(gui: ScreenGui, mode: SafeMode)
	gui.ScreenInsets = INSETS[mode]
end

-- Menus that take over the screen. While one is open on a touch device the HUD hides Roblox's
-- thumbstick and jump button (GuiService.TouchControlsEnabled), which would otherwise sit over the
-- menu's buttons and steal their taps.
local modals: { Instance } = {}

local function shown(item: Instance): boolean
	if item:IsA("LayerCollector") then
		return item.Enabled
	end
	if not (item :: GuiObject).Visible then
		return false
	end
	local screen = item:FindFirstAncestorWhichIsA("LayerCollector")
	return screen == nil or screen.Enabled
end

function UiKit.trackModal(item: Instance)
	table.insert(modals, item)
end

function UiKit.anyModalOpen(): boolean
	for _, item in modals do
		if item.Parent and shown(item) then
			return true
		end
	end
	return false
end

-- Touch-first device: a phone or tablet without a keyboard.
function UiKit.isTouch(): boolean
	if game:GetService("RunService"):IsStudio() then
		local forced = game:GetService("Workspace"):GetAttribute("DebugTouch")
		if type(forced) == "boolean" then
			return forced
		end
	end
	local UserInputService = game:GetService("UserInputService")
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- Run `fn` now and whenever the screen or a safe area changes (or a Studio debug override does).
function UiKit.onViewport(fn: () -> ())
	local Workspace = game:GetService("Workspace")
	fn()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(fn)
	end
	for _, gui in { probe("device"), probe("core") } do
		if gui then
			gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fn)
		end
	end
	Workspace:GetAttributeChangedSignal("DebugViewport"):Connect(fn)
	Workspace:GetAttributeChangedSignal("DebugTouch"):Connect(fn)
end

-- Is this a small screen (a phone), where layouts switch to their compact form?
function UiKit.isCompact(): boolean
	local area = UiKit.area("core")
	return math.min(area.X / UiKit.REFERENCE.X, area.Y / UiKit.REFERENCE.Y) < 0.7
end

-- Keep a UIScale matched to a safe area so a layout made at `reference` (default REFERENCE)
-- fits any screen. `reference` may be a function, for layouts that change size.
function UiKit.autoScale(
	scale: UIScale,
	minimum: number?,
	maximum: number?,
	mode: SafeMode?,
	reference: (() -> Vector2)?
)
	UiKit.onViewport(function()
		local area = UiKit.area(mode)
		local ref = if reference then reference() else UiKit.REFERENCE
		local factor = math.min(area.X / ref.X, area.Y / ref.Y)
		scale.Scale = math.clamp(factor, minimum or 0.45, maximum or 1.6)
	end)
end

-- A full-screen ScreenGui whose `Root` frame is REFERENCE-sized, centred and auto-scaled.
function UiKit.screen(name: string, order: number, parent: Instance): (ScreenGui, Frame)
	local gui = UiKit.new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- clear of the notch and Roblox's buttons
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = order,
		Parent = parent,
	})
	local root = UiKit.new("Frame", {
		Name = "Root",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(UiKit.REFERENCE.X, UiKit.REFERENCE.Y),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	local scale = Instance.new("UIScale")
	scale.Parent = root
	-- a screen may shrink its reference (UiKit.setReference) for its compact phone layout
	UiKit.autoScale(scale, nil, nil, "core", function()
		local ref = root:GetAttribute("Reference")
		return if typeof(ref) == "Vector2" then ref else UiKit.REFERENCE
	end)
	return gui, root
end

-- Change a UiKit.screen root's reference size (its layout's bounding box) and rescale to fit.
function UiKit.setReference(root: Frame, size: Vector2)
	root.Size = UDim2.fromOffset(size.X, size.Y)
	root:SetAttribute("Reference", size)
end

-- Grow a centred modal window on small screens (phones): the root scale that fits 1280x720 makes
-- its text tiny there, so the window gets its own extra UIScale to fill most of the viewport.
-- Large screens are left alone. `size` is the window's reference size.
function UiKit.fitModal(window: GuiObject, size: Vector2)
	local scale = Instance.new("UIScale")
	scale.Name = "ModalFit"
	scale.Parent = window
	UiKit.onViewport(function()
		local area = UiKit.area("core")
		local root = math.clamp(math.min(area.X / UiKit.REFERENCE.X, area.Y / UiKit.REFERENCE.Y), 0.45, 1.6)
		if root >= 0.8 then
			scale.Scale = 1
			return
		end
		local target = math.min(area.X * 0.98 / size.X, area.Y * 0.98 / size.Y)
		scale.Scale = math.clamp(target / root, 1, 1.8)
	end)
end

-- A lacquer panel with the theme's corner, outline and gold trim.
function UiKit.panel(props: { [string]: any }): Frame
	local base: { [string]: any } = {
		BackgroundColor3 = UiKit.PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
	}
	for key, value in props do
		base[key] = value
	end
	local frame = UiKit.new("Frame", base)
	UiKit.corner(12).Parent = frame
	UiKit.stroke(UiKit.OUTLINE, 3).Parent = frame
	return frame
end

-- A theme button: dark slot fill, outline, light text. Text stays readable on every fill.
function UiKit.button(props: { [string]: any }): TextButton
	local base: { [string]: any } = {
		BackgroundColor3 = UiKit.SLOT,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = UiKit.HEAVY_FONT,
		TextColor3 = UiKit.INK_LIGHT,
		TextSize = 24,
	}
	for key, value in props do
		base[key] = value
	end
	local button = UiKit.new("TextButton", base)
	UiKit.corner(10).Parent = button
	UiKit.stroke(UiKit.OUTLINE, 3).Parent = button
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = button
	return button
end

function UiKit.hex(color: Color3): string
	return "#" .. color:ToHex()
end

return UiKit
