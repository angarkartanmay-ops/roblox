--!strict
-- The animated GODLIKE name: a gold-white UIGradient that sweeps across a label forever, plus a soft
-- pulse of its stroke. Used on every board, the nameplates and the kill feed. One RenderStepped loop
-- drives every registered gradient; labels that leave the game drop out on their own.

local RunService = game:GetService("RunService")

local Godlike = {}

local GOLD = Color3.fromRGB(255, 196, 64)
local WHITE = Color3.fromRGB(255, 250, 230)
local AMBER = Color3.fromRGB(255, 140, 30)

local gradients: { [UIGradient]: boolean } = {}
local started = false

local function sequence(): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, AMBER),
		ColorSequenceKeypoint.new(0.35, GOLD),
		ColorSequenceKeypoint.new(0.5, WHITE),
		ColorSequenceKeypoint.new(0.65, GOLD),
		ColorSequenceKeypoint.new(1, AMBER),
	})
end

local function start()
	if started then
		return
	end
	started = true
	RunService.RenderStepped:Connect(function()
		local t = os.clock()
		local offset = (t * 0.6) % 2 - 1
		for gradient in gradients do
			if gradient.Parent == nil then
				gradients[gradient] = nil
			else
				gradient.Offset = Vector2.new(offset, 0)
				gradient.Rotation = 10 * math.sin(t * 2)
			end
		end
	end)
end

-- Make `label` shimmer gold (on = true) or plain again (on = false).
function Godlike.apply(label: TextLabel | TextButton, on: boolean)
	local existing = label:FindFirstChild("GodlikeGradient")
	if not on then
		if existing then
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	start()
	local text: any = label -- TextLabel or TextButton: both carry TextColor3
	text.TextColor3 = Color3.new(1, 1, 1)
	local gradient = Instance.new("UIGradient")
	gradient.Name = "GodlikeGradient"
	gradient.Color = sequence()
	gradient.Parent = label
	gradients[gradient] = true
end

Godlike.GOLD = GOLD

return Godlike
