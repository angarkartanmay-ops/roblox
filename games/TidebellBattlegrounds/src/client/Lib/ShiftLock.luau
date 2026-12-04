--!strict
-- Shift lock for every player: one toggle that locks the cursor to the middle of the screen, moves
-- the camera over the right shoulder and turns the character to face where the camera looks. It
-- feels like Roblox's own shift lock, which many players have switched off in their settings and
-- which phones never get (the place sets EnableMouseLockOption off so the two never fight).
--
-- Input runs through the Input Action System: one Bool action with keyboard and gamepad bindings
-- plus a UIButton binding per on-screen button, so a key press and a tap do exactly the same thing.
-- While `cursorFree()` says a menu or wheel needs the pointer, the cursor is let go but shift lock
-- stays on, and it locks again as soon as the menu closes. While the camera follows someone else
-- (spectating), shift lock pauses and leaves your own character alone.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

export type Options = {
	key: Enum.KeyCode,
	-- a gamepad button for the same toggle (pick one the game does not already use)
	gamepad: Enum.KeyCode?,
	cursorFree: (() -> boolean)?,
	-- where the camera looks, if the game adds a shake on top of the camera (so the body does not
	-- twitch with it); defaults to the camera's own look vector
	look: (() -> Vector3)?,
}

local ShiftLock = {}

-- the same over-the-shoulder offset as Roblox's own shift lock
ShiftLock.OFFSET = Vector3.new(1.75, 0, 0)

-- the right-hand twin of each left-hand key, so either Shift (or Ctrl) works
local TWIN: { [Enum.KeyCode]: Enum.KeyCode } = {
	[Enum.KeyCode.LeftShift] = Enum.KeyCode.RightShift,
	[Enum.KeyCode.LeftControl] = Enum.KeyCode.RightControl,
	[Enum.KeyCode.LeftAlt] = Enum.KeyCode.RightAlt,
}

local enabled = false
local started = false
local cursorFree: (() -> boolean)? = nil
local lookOverride: (() -> Vector3)? = nil
local action: InputAction? = nil
local pendingButtons: { GuiButton } = {}
local listeners: { (boolean) -> () } = {}

-- what we changed, so it can be put back exactly
local mouseLocked = false
local held: Humanoid? = nil
local savedAutoRotate = true
local savedOffset = Vector3.zero

local function restoreHumanoid()
	local humanoid = held
	held = nil
	if humanoid and humanoid.Parent then
		humanoid.AutoRotate = savedAutoRotate
		humanoid.CameraOffset = savedOffset
	end
end

local function freeMouse()
	if mouseLocked then
		mouseLocked = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end

local function wantsCursor(): boolean
	if UserInputService:GetFocusedTextBox() then
		return true
	end
	local check = cursorFree
	return check ~= nil and check()
end

-- Is the camera following this character (not a crewmate being spectated, not a cutscene part)?
local function followsOwn(camera: Camera, character: Model): boolean
	local subject = camera.CameraSubject
	return subject ~= nil and subject:IsDescendantOf(character)
end

-- Runs right after the default camera each frame.
local function step()
	if not enabled then
		return
	end
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = humanoid and humanoid.RootPart
	local camera = workspace.CurrentCamera
	if not (character and humanoid and root and camera) or not followsOwn(camera, character) then
		-- dead, loading or spectating: nothing of ours to steer, and the pointer may be needed
		freeMouse()
		restoreHumanoid()
		return
	end
	if wantsCursor() then
		freeMouse()
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		mouseLocked = true
	end

	if held ~= humanoid then
		restoreHumanoid()
		held = humanoid
		savedAutoRotate = humanoid.AutoRotate
		savedOffset = humanoid.CameraOffset
	end
	humanoid.AutoRotate = false
	humanoid.CameraOffset = ShiftLock.OFFSET
	-- never turn a body that the game is holding still (downed, stunned, seated, anchored)
	if humanoid.Health <= 0 or humanoid.Sit or humanoid.PlatformStand or humanoid.WalkSpeed <= 0 or root.Anchored then
		return
	end
	local getLook = lookOverride
	local look = if getLook then getLook() else camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		return
	end
	root.CFrame = CFrame.lookAlong(root.Position, flat.Unit)
end

function ShiftLock.isOn(): boolean
	return enabled
end

function ShiftLock.set(on: boolean)
	if on == enabled then
		return
	end
	enabled = on
	if not on then
		freeMouse()
		restoreHumanoid()
	end
	for _, listener in listeners do
		task.spawn(listener, on)
	end
end

function ShiftLock.toggle()
	ShiftLock.set(not enabled)
end

-- `listener(on)` runs every time shift lock is switched on or off.
function ShiftLock.onChanged(listener: (boolean) -> ())
	table.insert(listeners, listener)
end

local function bind(target: InputAction, name: string, key: Enum.KeyCode)
	local binding = Instance.new("InputBinding")
	binding.Name = name
	binding.KeyCode = key
	binding.Parent = target
end

local function bindButton(target: InputAction, button: GuiButton)
	local binding = Instance.new("InputBinding")
	-- the full name keeps two buttons that share a Name (HUD and menu) apart
	binding.Name = `Button_{button:GetFullName()}`
	binding.UIButton = button
	binding.Parent = target
end

-- Lets an on-screen button toggle shift lock (a tap on touch, a click with a free cursor).
function ShiftLock.addButton(button: GuiButton)
	local target = action
	if target then
		bindButton(target, button)
	else
		table.insert(pendingButtons, button)
	end
end

function ShiftLock.start(options: Options)
	if started then
		return
	end
	started = true
	cursorFree = options.cursorFree
	lookOverride = options.look

	local context = Instance.new("InputContext")
	context.Name = "ShiftLockContext"
	local toggle = Instance.new("InputAction")
	toggle.Name = "ToggleShiftLock"
	toggle.Type = Enum.InputActionType.Bool
	toggle.Parent = context
	bind(toggle, "Keyboard", options.key)
	local twin = TWIN[options.key]
	if twin then
		bind(toggle, "KeyboardTwin", twin)
	end
	if options.gamepad then
		bind(toggle, "Gamepad", options.gamepad)
	end
	action = toggle
	for _, button in pendingButtons do
		bindButton(toggle, button)
	end
	table.clear(pendingButtons)
	-- a context only registers once it sits under the local player (or another live place)
	context.Parent = Players.LocalPlayer

	toggle.Pressed:Connect(function()
		-- typing a capital letter into a text box is not a toggle
		if UserInputService:GetFocusedTextBox() then
			return
		end
		ShiftLock.toggle()
	end)
	RunService:BindToRenderStep("ShiftLock", Enum.RenderPriority.Camera.Value + 2, step)
	Players.LocalPlayer.CharacterRemoving:Connect(function()
		held = nil
	end)
end

return ShiftLock
