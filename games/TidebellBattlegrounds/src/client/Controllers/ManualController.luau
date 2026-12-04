--!strict
-- The "How to play" book: a window with one tab per chapter (shared/Manual). Opened with H or the
-- ? button beside the champion badge, and once by itself after the first champion pick of a visit.
-- The shift lock button sits beside it (Lib/ShiftLock does the work). Pure presentation.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Manual = require(ReplicatedStorage.Shared.Manual)
local ShiftLock = require("../Lib/ShiftLock")
local UiKit = require("../Lib/UiKit")
local SelectController = require("./SelectController")

local ManualController = {}

local SIZE = Vector2.new(760, 560)
local GOLD = UiKit.GOLD
local PANEL = Color3.fromRGB(24, 26, 36)
local PANEL_ALT = Color3.fromRGB(36, 39, 52)
local SLOT = Color3.fromRGB(48, 52, 68)
local ACTIVE = Color3.fromRGB(32, 128, 136)
local OUTLINE = Color3.fromRGB(10, 11, 16)
local DIM = Color3.fromRGB(196, 190, 178)

local function panel(props: { [string]: any }): Frame
	local base: { [string]: any } = { BackgroundColor3 = PANEL, BorderSizePixel = 0 }
	for key, value in props do
		base[key] = value
	end
	local frame = UiKit.new("Frame", base)
	UiKit.corner(12).Parent = frame
	UiKit.stroke(OUTLINE, 2).Parent = frame
	return frame
end

local function button(props: { [string]: any }): TextButton
	local base: { [string]: any } = {
		BackgroundColor3 = SLOT,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = UiKit.HEAVY_FONT,
		TextColor3 = UiKit.PAPER,
		TextSize = 22,
	}
	for key, value in props do
		base[key] = value
	end
	local b = UiKit.new("TextButton", base)
	UiKit.corner(10).Parent = b
	UiKit.stroke(OUTLINE, 2).Parent = b
	return b
end

local window: Frame
local page: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local current = Manual.CHAPTERS[1].id

local function wrapped(parent: Instance, text: string, size: number, order: number, props: { [string]: any }?)
	local base: { [string]: any } = {
		Text = text,
		TextSize = size,
		TextWrapped = true,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order,
		Parent = parent,
	}
	if props then
		for key, value in props do
			base[key] = value
		end
	end
	return UiKit.label(base)
end

local function controlsTable(parent: Instance, rows: { Manual.Row }, order: number)
	local grid = UiKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order,
		Parent = parent,
	})
	UiKit.list(Enum.FillDirection.Vertical, 2).Parent = grid
	local widths = { 0.34, 0.22, 0.22, 0.22 }
	local function row(i: number, cells: { string }, header: boolean)
		local line = UiKit.new("Frame", {
			BackgroundColor3 = if header then OUTLINE else PANEL_ALT,
			BackgroundTransparency = if header or i % 2 == 0 then 0 else 1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = i,
			Parent = grid,
		})
		UiKit.corner(6).Parent = line
		UiKit.padding(5).Parent = line
		local x = 0
		for c, cell in cells do
			UiKit.label({
				Text = cell,
				TextSize = if header then 12 else 15,
				Font = if header or c == 1 then UiKit.HEAVY_FONT else UiKit.BODY_FONT,
				TextColor3 = if header then DIM elseif c == 1 then UiKit.PAPER else GOLD,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.new(x, 4, 0, 0),
				Size = UDim2.new(widths[c], -8, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Parent = line,
			})
			x += widths[c]
		end
	end
	row(0, { "ACTION", "PC", "GAMEPAD", "TOUCH" }, true)
	for i, r in rows do
		row(i, { r.action, r.pc, r.pad, r.touch }, false)
	end
end

local function render()
	for id, button in tabButtons do
		button.BackgroundColor3 = if id == current then ACTIVE else SLOT
	end
	for _, child in page:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local chapter = Manual.CHAPTERS[1]
	for _, c in Manual.CHAPTERS do
		if c.id == current then
			chapter = c
		end
	end
	for i, section in chapter.sections do
		local card = panel({
			BackgroundColor3 = PANEL_ALT,
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = i,
			Parent = page,
		})
		UiKit.padding(12).Parent = card
		UiKit.list(Enum.FillDirection.Vertical, 6).Parent = card
		local heading = wrapped(card, section.heading, 22, 1, { Font = UiKit.TITLE_FONT, TextColor3 = GOLD })
		UiKit.textStroke(OUTLINE, 1.5).Parent = heading
		local order = 2
		if section.text then
			wrapped(card, section.text, 16, order, { TextColor3 = UiKit.PAPER })
			order += 1
		end
		if section.bullets then
			for _, b in section.bullets do
				wrapped(card, `•  {b}`, 15, order, { TextColor3 = UiKit.PAPER })
				order += 1
			end
		end
		if section.rows then
			controlsTable(card, section.rows, order)
		end
	end
	page.CanvasPosition = Vector2.zero
end

function ManualController.isOpen(): boolean
	return window.Visible
end

function ManualController.toggle()
	window.Visible = not window.Visible
	if window.Visible then
		render()
	end
end

local function build(root: Instance)
	window = panel({
		Name = "GuideWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(SIZE.X, SIZE.Y),
		Visible = false,
		ZIndex = 6,
		Parent = root,
	})
	local fit = UiKit.new("UIScale", { Parent = window })
	local function refit()
		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else SIZE
		fit.Scale = math.clamp(math.min(viewport.X * 0.96 / SIZE.X, viewport.Y * 0.88 / SIZE.Y), 0.45, 1.25)
	end
	refit()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
	end
	local title = UiKit.label({
		Name = "Title",
		Position = UDim2.fromOffset(20, 10),
		Size = UDim2.new(1, -80, 0, 40),
		Text = Manual.TITLE,
		Font = UiKit.TITLE_FONT,
		TextSize = 34,
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	UiKit.textStroke(OUTLINE, 2).Parent = title
	local close = button({
		Name = "Close",
		Text = "X",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(44, 44),
		Parent = window,
	})
	close.Activated:Connect(function()
		window.Visible = false
	end)

	local tabs = UiKit.new("ScrollingFrame", {
		Name = "Chapters",
		Position = UDim2.fromOffset(16, 62),
		Size = UDim2.new(1, -32, 0, 50),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.X,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		Parent = window,
	})
	local tabList = UiKit.list(Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Left)
	tabList.VerticalAlignment = Enum.VerticalAlignment.Top
	tabList.Parent = tabs
	for i, chapter in Manual.CHAPTERS do
		local b = button({
			Name = `Tab_{chapter.id}`,
			Text = `{chapter.icon} {string.upper(chapter.title)}`,
			Size = UDim2.fromOffset(0, 42),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 16,
			LayoutOrder = i,
			Parent = tabs,
		})
		local pad = UiKit.padding(0)
		pad.PaddingLeft = UDim.new(0, 12)
		pad.PaddingRight = UDim.new(0, 12)
		pad.Parent = b
		b.Activated:Connect(function()
			current = chapter.id
			render()
		end)
		tabButtons[chapter.id] = b
	end

	page = UiKit.new("ScrollingFrame", {
		Name = "Page",
		Position = UDim2.fromOffset(16, 120),
		Size = UDim2.new(1, -32, 1, -136),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = window,
	})
	local pageList = UiKit.list(Enum.FillDirection.Vertical, 8)
	pageList.VerticalAlignment = Enum.VerticalAlignment.Top
	pageList.Parent = page
end

function ManualController.init(_self: any)
	local screen = UiKit.new("ScreenGui", {
		Name = "Guide",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 8,
	})
	-- the ? button sits just right of the champion badge (HudController: 12, 8, 270 x 62)
	local open = button({
		Name = "GuideButton",
		Text = "?",
		Position = UDim2.fromOffset(290, 8),
		Size = UDim2.fromOffset(48, 48),
		TextSize = 28,
		Font = UiKit.TITLE_FONT,
		Parent = screen,
	})
	open.Activated:Connect(ManualController.toggle)
	open.Visible = not SelectController.isOpen()
	-- shift lock (Shift on a keyboard), just right of the ? button
	local lock = button({
		Name = "ShiftLockButton",
		Text = "🔓",
		Position = UDim2.fromOffset(344, 8),
		Size = UDim2.fromOffset(48, 48),
		TextSize = 24,
		Font = UiKit.BODY_FONT,
		Parent = screen,
	})
	lock.Visible = open.Visible
	ShiftLock.addButton(lock)
	ShiftLock.onChanged(function(on)
		lock.Text = if on then "🔒" else "🔓"
		lock.BackgroundColor3 = if on then ACTIVE else SLOT
	end)
	-- the intro: once per visit, right after the first champion pick
	local introShown = false
	SelectController.onToggled(function(selecting)
		open.Visible = not selecting
		lock.Visible = not selecting
		if not selecting and not introShown then
			introShown = true
			if not window.Visible then
				ManualController.toggle()
			end
		end
		if selecting and window.Visible then
			window.Visible = false
		end
	end)
	build(screen :: any)
	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function ManualController.start(_self: any)
	-- shift lock lets the cursor go while the guide or the champion select is open
	ShiftLock.start({
		key = Enum.KeyCode.LeftShift,
		gamepad = Enum.KeyCode.ButtonR3,
		cursorFree = function()
			return window.Visible or SelectController.isOpen()
		end,
	})
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.H then
			ManualController.toggle()
		end
	end)
end

return ManualController
