--!strict
-- The Rift on the client: the party panel the shrine opens (invite souls in this server and online
-- friends in other servers, then cross), invite popups, the Yomi countdowns and the GOLDEN moment.
-- Every button only sends a Request; RiftService checks pieces, party size and friendship.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Remotes = require("../Lib/Remotes")
local Soul = require("../Lib/Soul")
local UiKit = require("../Lib/UiKit")
local Godlike = require("../Lib/Godlike")
local SoundController = require("./SoundController")

local RiftController = {}

local localPlayer = Players.LocalPlayer
local YOMI = Color3.fromRGB(190, 120, 255)
local MAX_FRIENDS = 50

type Member = { userId: number, name: string }

local panel: Frame
local list: ScrollingFrame
local status: TextLabel
local popups: Frame
local banner: TextLabel
local golden: TextLabel

local invitedIds: { [number]: boolean } = {}
local countdownTo = 0
local countdownLabel = ""

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function clearList()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function row(order: number, name: string, note: string, button: string?, onClick: (() -> ())?)
	local frame = UiKit.new("Frame", {
		Name = `Row{order}`,
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, 44),
		BackgroundColor3 = UiKit.PANEL_ALT,
		BorderSizePixel = 0,
		Parent = list,
	})
	UiKit.corner(8).Parent = frame
	UiKit.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -150, 1, 0),
		Text = `{name}  <font color="#B9B1A2">{note}</font>`,
		RichText = true,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = frame,
	})
	if button and onClick then
		local b = UiKit.button({
			Text = button,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -6, 0.5, 0),
			Size = UDim2.fromOffset(120, 34),
			TextSize = 15,
			Parent = frame,
		})
		b.Activated:Connect(onClick)
	end
end

local function friendsElsewhere(): { Member }
	local out: { Member } = {}
	local ok, friends = pcall(function()
		return localPlayer:GetFriendsOnline(MAX_FRIENDS)
	end)
	if not ok or type(friends) ~= "table" then
		return out
	end
	for _, friend in friends :: { any } do
		-- only friends in this experience but another server can be pulled across
		local inThisGame = friend.PlaceId == game.PlaceId
		if inThisGame and type(friend.VisitorId) == "number" and not Players:GetPlayerByUserId(friend.VisitorId) then
			table.insert(out, { userId = friend.VisitorId, name = tostring(friend.DisplayName or friend.UserName) })
		end
	end
	return out
end

local function showParty(view: { [string]: any })
	panel.Visible = true
	clearList()
	invitedIds = {}
	for _, userId in view.invited or {} do
		invitedIds[userId] = true
	end
	local accepted: { [number]: boolean } = {}
	local order = 0
	order += 1
	row(order, localPlayer.DisplayName, "summoner")
	for _, member: Member in view.accepted or {} do
		accepted[member.userId] = true
		order += 1
		row(order, member.name, "crossing with you")
	end
	for _, member: Member in view.nearby or {} do
		if not accepted[member.userId] then
			order += 1
			local sent = invitedIds[member.userId]
			row(
				order,
				member.name,
				if sent then "invited" else "in this server",
				if sent then "RE-INVITE" else "INVITE",
				function()
					Soul.request("riftInvite", member.userId)
				end
			)
		end
	end
	task.spawn(function()
		for _, friend in friendsElsewhere() do
			if not panel.Visible then
				return
			end
			order += 1
			row(order, friend.name, "friend, other server", "INVITE", function()
				Soul.request("riftInvite", friend.userId)
			end)
		end
	end)
	status.Text = `{1 + #(view.accepted or {})} / 8 souls. Friendly fire is ON in Yomi: only the last hit is crowned.`
end

local function popup(text: string, yes: string, onYes: () -> ())
	local frame = UiKit.panel({
		Size = UDim2.fromOffset(420, 120),
		Parent = popups,
	})
	UiKit.label({
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 56),
		Text = text,
		TextSize = 17,
		TextWrapped = true,
		Parent = frame,
	})
	local accept = UiKit.button({
		Text = yes,
		Position = UDim2.new(0, 14, 1, -48),
		Size = UDim2.fromOffset(190, 38),
		BackgroundColor3 = UiKit.LACQUER,
		Parent = frame,
	})
	local decline = UiKit.button({
		Text = "IGNORE",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 1, -48),
		Size = UDim2.fromOffset(150, 38),
		Parent = frame,
	})
	accept.Activated:Connect(function()
		onYes()
		frame:Destroy()
	end)
	decline.Activated:Connect(function()
		frame:Destroy()
	end)
	task.delay(30, function()
		if frame.Parent then
			frame:Destroy()
		end
	end)
end

local function showBanner(text: string, seconds: number)
	banner.Text = text
	banner.Visible = true
	task.delay(seconds, function()
		if banner.Text == text then
			banner.Visible = false
		end
	end)
end

local function celebrate(name: string, userId: number)
	golden.Text = `{name}\nGODLIKE`
	golden.Visible = true
	golden.TextTransparency = 0
	Godlike.apply(golden, true)
	local mine = userId == localPlayer.UserId
	SoundController.play("bell", nil, if mine then 1.6 else 1, if mine then 0.8 else 1)
	task.delay(8, function()
		golden.Visible = false
	end)
end

local function onFx(event: any, data: any)
	if type(data) ~= "table" then
		return
	end
	if event == "party" then
		showParty(data)
	elseif event == "invite" and type(data.fromUserId) == "number" then
		popup(`{tostring(data.from)} invites you into the Rift to face the Master God.`, "FOLLOW", function()
			Soul.request("riftAccept", data.fromUserId)
		end)
	elseif event == "farInvite" and type(data.code) == "string" then
		popup(`{tostring(data.from)} (another server) invites you into the Rift.`, "JOIN THEM", function()
			Soul.request("riftJoinFar", data.code)
		end)
	elseif event == "joined" then
		showBanner(`You will cross with {tostring(data.summoner)}. Stay close to the shrine.`, 6)
	elseif event == "launched" then
		panel.Visible = false
		showBanner(`{tostring(data.summoner)}'s party crossed into Yomi.`, 5)
	elseif event == "gather" and type(data.wakeAt) == "number" then
		countdownTo, countdownLabel = data.wakeAt, "The Master God wakes in"
	elseif event == "wake" and type(data.endsAt) == "number" then
		countdownTo, countdownLabel = data.endsAt, "Yomi collapses in"
		showBanner("YOMOTSU WAKES. Trust no one.", 4)
	elseif event == "golden" then
		celebrate(tostring(data.name), tonumber(data.userId) or 0)
	elseif event == "over" then
		countdownTo = 0
		showBanner(tostring(data.message or "The Rift closes."), tonumber(data.home) or 10)
	end
end

function RiftController.init(_self: any)
	local _gui, root = UiKit.screen("Rift", 40, localPlayer:WaitForChild("PlayerGui"))
	panel = UiKit.panel({
		Name = "PartyPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 480),
		Visible = false,
		Parent = root,
	})
	UiKit.fitModal(panel, Vector2.new(560, 480))
	UiKit.trackModal(panel)
	local title = UiKit.label({
		Position = UDim2.fromOffset(18, 8),
		Size = UDim2.new(1, -80, 0, 44),
		Text = "THE RIFT TO YOMI",
		Font = UiKit.TITLE_FONT,
		TextSize = 34,
		TextColor3 = YOMI,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = panel,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = title
	local close = UiKit.button({
		Text = "X",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 10),
		Size = UDim2.fromOffset(44, 44),
		Parent = panel,
	})
	close.Activated:Connect(function()
		panel.Visible = false
	end)
	status = UiKit.label({
		Position = UDim2.fromOffset(18, 54),
		Size = UDim2.new(1, -36, 0, 40),
		Text = "",
		TextSize = 15,
		TextWrapped = true,
		TextColor3 = UiKit.INK_DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = panel,
	})
	list = UiKit.new("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 100),
		Size = UDim2.new(1, -28, 1, -170),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = panel,
	})
	local listLayout = UiKit.list(Enum.FillDirection.Vertical, 6)
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	listLayout.Parent = list
	local cross = UiKit.button({
		Text = "CROSS INTO YOMI",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(300, 50),
		TextSize = 22,
		BackgroundColor3 = UiKit.LACQUER,
		Parent = panel,
	})
	cross.Activated:Connect(function()
		Soul.request("riftLaunch")
	end)

	popups = UiKit.new("Frame", {
		Name = "Invites",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 244),
		Size = UDim2.fromOffset(420, 400),
		BackgroundTransparency = 1,
		Parent = root,
	})
	local popupsLayout = UiKit.list(Enum.FillDirection.Vertical, 8)
	popupsLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	popupsLayout.Parent = popups

	banner = UiKit.label({
		Name = "RiftBanner",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 196), -- under the boss bar and the Yomi clock
		Size = UDim2.fromOffset(760, 40),
		Text = "",
		Font = UiKit.HEAVY_FONT,
		TextSize = 24,
		TextColor3 = YOMI,
		Visible = false,
		Parent = root,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = banner

	local countdown = UiKit.label({
		Name = "RiftClock",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 112),
		Size = UDim2.fromOffset(500, 30),
		Text = "",
		TextSize = 20,
		Visible = false,
		Parent = root,
	})
	UiKit.textStroke(UiKit.OUTLINE, 2).Parent = countdown
	task.spawn(function()
		while true do
			task.wait(0.25)
			local left = countdownTo - now()
			countdown.Visible = countdownTo > 0 and left > 0
			if countdown.Visible then
				countdown.Text = string.format("%s %d:%02d", countdownLabel, left // 60, math.floor(left % 60))
			end
		end
	end)

	golden = UiKit.label({
		Name = "Golden",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.fromOffset(900, 160),
		Text = "",
		Font = UiKit.TITLE_FONT,
		TextSize = 72,
		TextWrapped = true,
		Visible = false,
		Parent = root,
	})
	UiKit.textStroke(UiKit.OUTLINE, 3).Parent = golden
end

function RiftController.start(_self: any)
	Remotes.RiftFx.OnClientEvent:Connect(onFx)
end

return RiftController
