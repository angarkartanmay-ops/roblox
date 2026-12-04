--!strict
-- Rounds and boards on the client:
--   * the round pill (top left): time left in the 2-minute round, your round kills and rank
--   * the soul panel: Soul Points, Ichor, Elixir pieces and the ASCENDED badge
--   * the boards window (L or the BOARDS button): Round / Today / All-Time, top 50 each, with the
--     daily Top 50 line marked (they Ascend) and GODLIKE names shimmering gold
--   * the podium card after each round
--   * a local board in the world at the Ferry Landing (today's top 10)
-- Everything is a mirror of Soul (ProfileSync / Boards); nothing here decides anything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Rounds = require(ReplicatedStorage.Shared.Rounds)
local Godlike = require("../Lib/Godlike")
local Soul = require("../Lib/Soul")
local ShiftLock = require("../Lib/ShiftLock")
local UiKit = require("../Lib/UiKit")
local ManualController = require("./ManualController")
local SelectController = require("./SelectController")

local LeaderboardController = {}

local localPlayer = Players.LocalPlayer
local GOLD = Color3.fromRGB(255, 205, 120)
local WORLD_BOARD_AT = Vector3.new(30, 50, 176)

type Tab = "round" | "daily" | "allTime"

local gui: ScreenGui
local hud: Frame
local roundTitle: TextLabel
local roundLine: TextLabel
local soulLine: TextLabel
local ascendBadge: TextLabel
local window: Frame
local rowsFrame: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local currentTab: Tab = "daily"
local podium: Frame
local podiumLines: TextLabel
local podiumToken = 0
local worldRows: { TextLabel } = {}
local worldPart: Part? = nil
local buttonListeners: { () -> () } = {}
local hudRoot: Frame
local hudScale: UIScale

local function rankOf(list: { Soul.Entry }, userId: number): number?
	for index, entry in list do
		if entry.userId == userId then
			return index
		end
	end
	return nil
end

local function scoreOf(list: { Soul.Entry }, userId: number): number
	for _, entry in list do
		if entry.userId == userId then
			return entry.score
		end
	end
	return 0
end

---------------------------------------------------------------------------------------------------
-- HUD pill and soul panel

local function buildHud(root: Frame)
	hud = UiKit.new("Frame", {
		Name = "SixGodsHud",
		-- top right, under the kill feed: the top left belongs to Petals and the minimap
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 214),
		Size = UDim2.fromOffset(300, 212),
		BackgroundTransparency = 1,
		Parent = root,
	})
	local pill = UiKit.panel({ Name = "RoundPill", Size = UDim2.fromOffset(300, 56), Parent = hud })
	roundTitle = UiKit.label({
		Name = "RoundTitle",
		Position = UDim2.fromOffset(12, 4),
		Size = UDim2.new(1, -24, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UiKit.TITLE_FONT,
		TextSize = 24,
		TextColor3 = GOLD,
		Parent = pill,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = roundTitle
	roundLine = UiKit.label({
		Name = "RoundLine",
		Position = UDim2.fromOffset(12, 30),
		Size = UDim2.new(1, -24, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 15,
		TextColor3 = UiKit.INK_DIM,
		Parent = pill,
	})
	local soul = UiKit.panel({
		Name = "SoulPanel",
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.fromOffset(300, 56),
		Parent = hud,
	})
	soulLine = UiKit.label({
		Name = "SoulLine",
		Position = UDim2.fromOffset(12, 4),
		Size = UDim2.new(1, -24, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UiKit.HEAVY_FONT,
		TextSize = 17,
		RichText = true,
		Parent = soul,
	})
	ascendBadge = UiKit.label({
		Name = "Ascended",
		Position = UDim2.fromOffset(12, 30),
		Size = UDim2.new(1, -24, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 14,
		Parent = soul,
	})

	local function button(name: string, text: string, x: number, onClick: () -> ())
		local b = UiKit.button({
			Name = name,
			Text = text,
			Position = UDim2.fromOffset(x, 124),
			Size = UDim2.fromOffset(147, 42),
			TextSize = 17,
			Parent = hud,
		})
		b.Activated:Connect(onClick)
	end
	button("ArsenalButton", "ARSENAL  [B]", 0, function()
		for _, listener in buttonListeners do
			task.spawn(listener)
		end
	end)
	button("BoardsButton", "BOARDS  [L]", 153, function()
		LeaderboardController.toggle()
	end)
	local guide = UiKit.button({
		Name = "GuideButton",
		Text = "HOW TO PLAY  [H]",
		Position = UDim2.fromOffset(0, 172),
		Size = UDim2.fromOffset(180, 36),
		TextSize = 16,
		Parent = hud,
	})
	guide.Activated:Connect(ManualController.toggle)
	local lock = UiKit.button({
		Name = "ShiftLockButton",
		Text = "LOCK  [SHIFT]",
		Position = UDim2.fromOffset(186, 172),
		Size = UDim2.fromOffset(114, 36),
		TextSize = 15,
		Parent = hud,
	})
	ShiftLock.addButton(lock)
	ShiftLock.onChanged(function(on)
		lock.BackgroundColor3 = if on then UiKit.LACQUER else UiKit.SLOT
	end)
	hudRoot = root
	hudScale = Instance.new("UIScale")
	hudScale.Parent = hud
end

-- Desktop: a stack in the top right under the kill feed. Touch: the bottom right belongs to the
-- touch controls, so the HUD becomes one strip at the top centre (round pill + two big buttons)
-- with its own scale, and the soul panel folds away (the Arsenal shows the same numbers).
local function layoutHud()
	local touch = UiKit.isTouch()
	local soul = hud:FindFirstChild("SoulPanel") :: GuiObject?
	local arsenal = hud:FindFirstChild("ArsenalButton") :: GuiObject?
	local boards = hud:FindFirstChild("BoardsButton") :: GuiObject?
	local guide = hud:FindFirstChild("GuideButton") :: GuiObject?
	local lock = hud:FindFirstChild("ShiftLockButton") :: GuiObject?
	if not (soul and arsenal and boards and guide and lock) then
		return
	end
	if touch then
		local viewport = UiKit.area("core")
		hud.Parent = gui
		hud.AnchorPoint = Vector2.new(0.5, 0)
		hud.Position = UDim2.new(0.5, 0, 0, 4)
		hud.Size = UDim2.fromOffset(728, 56)
		hudScale.Scale = math.clamp(math.min(viewport.X / 1100, viewport.Y / 560), 0.6, 1.2)
		soul.Visible = false
		arsenal.Position = UDim2.fromOffset(308, 4)
		arsenal.Size = UDim2.fromOffset(150, 48)
		boards.Position = UDim2.fromOffset(466, 4)
		boards.Size = UDim2.fromOffset(150, 48)
		guide.Position = UDim2.fromOffset(624, 4)
		guide.Size = UDim2.fromOffset(48, 48)
		lock.Position = UDim2.fromOffset(676, 4)
		lock.Size = UDim2.fromOffset(48, 48);
		(arsenal :: any).Text = "ARSENAL"
		(boards :: any).Text = "BOARDS"
		(guide :: any).Text = "?"
		(lock :: any).Text = "🔒"
	else
		hud.Parent = hudRoot
		hud.AnchorPoint = Vector2.new(1, 0)
		hud.Position = UDim2.new(1, -12, 0, 214)
		hud.Size = UDim2.fromOffset(300, 212)
		hudScale.Scale = 1
		soul.Visible = true
		arsenal.Position = UDim2.fromOffset(0, 124)
		arsenal.Size = UDim2.fromOffset(147, 42)
		boards.Position = UDim2.fromOffset(153, 124)
		boards.Size = UDim2.fromOffset(147, 42)
		guide.Position = UDim2.fromOffset(0, 172)
		guide.Size = UDim2.fromOffset(180, 36)
		lock.Position = UDim2.fromOffset(186, 172)
		lock.Size = UDim2.fromOffset(114, 36);
		(arsenal :: any).Text = "ARSENAL  [B]"
		(boards :: any).Text = "BOARDS  [L]"
		(guide :: any).Text = "HOW TO PLAY  [H]"
		(lock :: any).Text = "LOCK  [SHIFT]"
	end
end

local function refreshHud()
	local t = Workspace:GetServerTimeNow()
	local phase = Rounds.phase(t)
	local rift = Workspace:GetAttribute("RiftServer") == true
	if rift then
		roundTitle.Text = "YOMI"
		roundLine.Text = "No rounds in the Rift. Last blow wins."
	else
		roundTitle.Text = if phase == "fight"
			then `ROUND  ·  {Rounds.clock(Rounds.remaining(t))}`
			else `RESULTS  ·  next in {Rounds.clock(Rounds.remaining(t))}`
		local boards = Soul.boards
		local mine = scoreOf(boards.round, localPlayer.UserId)
		local rank = rankOf(boards.daily, localPlayer.UserId)
		roundLine.Text = `Round kills {mine}  ·  Today {if rank then "#" .. rank else "unranked"}`
	end
	local profile = Soul.profile
	if profile then
		local pieces = 0
		for _, held in profile.elixir or {} do
			if held then
				pieces += 1
			end
		end
		soulLine.Text = string.format(
			'<font color="#9BE3FF">◆ %d</font>  Soul    <font color="#FF8A8A">✦ %d</font>  Ichor    <font color="#FFD27A">⚱ %d/6</font>',
			profile.soulPoints or 0,
			profile.ichor or 0,
			pieces
		)
		if profile.ascended then
			ascendBadge.Text = "ASCENDED  ·  the god islands are open"
			ascendBadge.TextColor3 = GOLD
		else
			ascendBadge.Text =
				`Ascend: today's Top 50, or win rounds ({profile.provingMarks or 0}/{Rounds.PROVING_MARKS})`
			ascendBadge.TextColor3 = UiKit.INK_DIM
		end
		if profile.memory then
			ascendBadge.Text ..= "  (offline save)"
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Boards window

local function rowFor(parent: Instance, index: number, entry: Soul.Entry): Frame
	local me = entry.userId == localPlayer.UserId
	local row = UiKit.new("Frame", {
		Name = `Row{index}`,
		LayoutOrder = index,
		Size = UDim2.new(1, -8, 0, 30),
		BackgroundColor3 = if me then UiKit.SLOT else UiKit.PANEL_ALT,
		BackgroundTransparency = if me then 0.05 else 0.35,
		BorderSizePixel = 0,
		Parent = parent,
	})
	UiKit.corner(6).Parent = row
	UiKit.label({
		Name = "Rank",
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.fromOffset(44, 30),
		Text = `#{index}`,
		Font = UiKit.HEAVY_FONT,
		TextSize = 17,
		TextColor3 = if index <= 3 then GOLD else UiKit.INK_DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	local godlike = Soul.isGodlike(entry.userId)
	local name = UiKit.label({
		Name = "Name",
		Position = UDim2.fromOffset(56, 0),
		Size = UDim2.new(1, -160, 1, 0),
		Text = (if godlike then "GODLIKE  " else "") .. entry.name,
		Font = UiKit.HEAVY_FONT,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = row,
	})
	Godlike.apply(name, godlike)
	UiKit.label({
		Name = "Score",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 0),
		Size = UDim2.fromOffset(90, 30),
		Text = `{entry.score}`,
		Font = UiKit.HEAVY_FONT,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = row,
	})
	return row
end

local function refreshWindow()
	if not window.Visible then
		return
	end
	for _, child in rowsFrame:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local list: { Soul.Entry } = (Soul.boards :: any)[currentTab] or {}
	for index, entry in list do
		rowFor(rowsFrame, index, entry)
		if currentTab == "daily" and index == Rounds.TOP_N then
			break
		end
	end
	if not list or #list == 0 then
		UiKit.new(
			"Frame",
			{ Name = "Empty", Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Parent = rowsFrame }
		)
		UiKit.label({
			Size = UDim2.new(1, 0, 0, 40),
			Text = "No kills yet. Go make some.",
			TextColor3 = UiKit.INK_DIM,
			Parent = rowsFrame:FindFirstChild("Empty"),
		})
	end
	for tab, button in tabButtons do
		button.BackgroundColor3 = if tab == currentTab then UiKit.LACQUER else UiKit.SLOT
	end
end

local function buildWindow(root: Frame)
	window = UiKit.panel({
		Name = "BoardsWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 520),
		Visible = false,
		ZIndex = 5,
		Parent = root,
	})
	UiKit.fitModal(window, Vector2.new(560, 520))
	UiKit.trackModal(window)
	local title = UiKit.label({
		Name = "Title",
		Position = UDim2.fromOffset(20, 10),
		Size = UDim2.new(1, -80, 0, 40),
		Text = "KILL BOARDS",
		Font = UiKit.TITLE_FONT,
		TextSize = 34,
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = title
	UiKit.label({
		Name = "Hint",
		Position = UDim2.fromOffset(20, 48),
		Size = UDim2.new(1, -40, 0, 20),
		Text = "Today's Top 50 Ascend, and so does anyone who wins 5 rounds (3+ kills).",
		TextSize = 14,
		TextColor3 = UiKit.INK_DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	local close = UiKit.button({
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
	local tabs: { { Tab | string } } = { { "round", "ROUND" }, { "daily", "TODAY" }, { "allTime", "ALL-TIME" } }
	for index, pair in tabs do
		local key: Tab = (pair[1] :: any) :: Tab
		local b = UiKit.button({
			Name = `Tab_{key}`,
			Text = pair[2],
			Position = UDim2.fromOffset(20 + (index - 1) * 176, 76),
			Size = UDim2.fromOffset(168, 42),
			TextSize = 18,
			Parent = window,
		})
		b.Activated:Connect(function()
			currentTab = key
			refreshWindow()
		end)
		tabButtons[key] = b
	end
	rowsFrame = UiKit.new("ScrollingFrame", {
		Name = "Rows",
		Position = UDim2.fromOffset(16, 128),
		Size = UDim2.new(1, -32, 1, -144),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = window,
	})
	local rowsFrameLayout = UiKit.list(Enum.FillDirection.Vertical, 4)
	rowsFrameLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	rowsFrameLayout.Parent = rowsFrame
end

function LeaderboardController.toggle()
	window.Visible = not window.Visible
	if window.Visible then
		podium.Visible = false -- the podium card sits where the window's header is
	end
	refreshWindow()
end

function LeaderboardController.onArsenalButton(listener: () -> ())
	table.insert(buttonListeners, listener)
end

---------------------------------------------------------------------------------------------------
-- Podium after a round

local function buildPodium(root: Frame)
	podium = UiKit.panel({
		Name = "Podium",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 150),
		Size = UDim2.fromOffset(420, 150),
		Visible = false,
		Parent = root,
	})
	local title = UiKit.label({
		Name = "Title",
		Position = UDim2.fromOffset(0, 6),
		Size = UDim2.new(1, 0, 0, 36),
		Text = "ROUND OVER",
		Font = UiKit.TITLE_FONT,
		TextSize = 32,
		TextColor3 = GOLD,
		Parent = podium,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = title
	podiumLines = UiKit.label({
		Name = "Lines",
		Position = UDim2.fromOffset(16, 44),
		Size = UDim2.new(1, -32, 1, -50),
		TextSize = 19,
		RichText = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = podium,
	})
end

local function showPodium(data: any)
	local lines = {}
	local medals = { "#FFD27A", "#D8DCE6", "#D49A62" }
	for index, entry in (if type(data.podium) == "table" then data.podium else {}) :: { any } do
		table.insert(
			lines,
			string.format(
				'<font color="%s">%d.</font>  %s  <font color="#B9B1A2">%d kills</font>',
				medals[index] or "#FFFFFF",
				index,
				tostring(entry.name),
				tonumber(entry.score) or 0
			)
		)
	end
	podiumLines.Text = if #lines > 0 then table.concat(lines, "\n") else "No soul fell this round."
	podiumToken += 1
	local token = podiumToken
	podium.Visible = not window.Visible
	task.delay(Rounds.RESULTS - 0.5, function()
		if token == podiumToken then
			podium.Visible = false
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- World board at the Ferry Landing (local only)

local function buildWorldBoard()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local character = localPlayer.Character
	params.FilterDescendantsInstances = if character then { character } else {}
	local hit = Workspace:Raycast(WORLD_BOARD_AT + Vector3.new(0, 200, 0), Vector3.new(0, -400, 0), params)
	local base = if hit then hit.Position else WORLD_BOARD_AT
	local board = Instance.new("Part")
	board.Name = "TodayBoard"
	board.Anchored = true
	board.CanCollide = true
	board.CanQuery = false
	board.Size = Vector3.new(12, 14, 0.6)
	board.Color = Color3.fromRGB(30, 26, 32)
	board.Material = Enum.Material.Wood
	-- face the landing's centre
	local face = Vector3.new(0, base.Y + 7, 150)
	board.CFrame = CFrame.lookAt(base + Vector3.new(0, 7, 0), face)
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 40
	surface.LightInfluence = 0
	surface.Parent = board
	local title = UiKit.label({
		Size = UDim2.new(1, 0, 0, 70),
		Text = "TODAY'S TOP 10",
		Font = UiKit.TITLE_FONT,
		TextSize = 60,
		TextColor3 = GOLD,
		Parent = surface,
	})
	UiKit.textStroke(UiKit.OUTLINE, 3).Parent = title
	for index = 1, 10 do
		local row = UiKit.label({
			Name = `Row{index}`,
			Position = UDim2.fromOffset(24, 70 + (index - 1) * 46),
			Size = UDim2.new(1, -48, 0, 44),
			Font = UiKit.HEAVY_FONT,
			TextSize = 34,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = surface,
		})
		worldRows[index] = row
	end
	board.Parent = Workspace
	worldPart = board
end

local function refreshWorldBoard()
	for index, row in worldRows do
		local entry = Soul.boards.daily[index]
		if entry then
			local godlike = Soul.isGodlike(entry.userId)
			row.Text = `{index}.  {if godlike then "GODLIKE " else ""}{entry.name}   {entry.score}`
			row.TextColor3 = if entry.userId == localPlayer.UserId then GOLD else UiKit.PAPER
			Godlike.apply(row, godlike)
		else
			row.Text = ""
		end
	end
end

---------------------------------------------------------------------------------------------------

function LeaderboardController.init(_self: any)
	local root: Frame
	gui, root = UiKit.screen("SixGods", 12, localPlayer:WaitForChild("PlayerGui"))
	buildHud(root)
	buildWindow(root)
	buildPodium(root)
	UiKit.onViewport(layoutHud)
	UserInputService.LastInputTypeChanged:Connect(layoutHud)
end

function LeaderboardController.start(_self: any)
	Soul.onProfile(refreshHud)
	Soul.onBoards(function()
		refreshHud()
		refreshWindow()
		refreshWorldBoard()
	end)
	Soul.onResults(showPodium)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.L or input.KeyCode == Enum.KeyCode.ButtonR3 then
			LeaderboardController.toggle()
		end
	end)
	task.spawn(function()
		if Workspace:GetAttribute("RiftServer") ~= true then
			buildWorldBoard()
			refreshWorldBoard()
		end
	end)
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < 0.25 then
			return
		end
		accumulator = 0
		gui.Enabled = not SelectController.overlayOpen()
		-- on touch the strip shares the top of the screen with every menu: fold it while one is open
		hud.Visible = not (UiKit.isTouch() and UiKit.anyModalOpen())
		refreshHud()
	end)
	local _ = worldPart
end

return LeaderboardController
