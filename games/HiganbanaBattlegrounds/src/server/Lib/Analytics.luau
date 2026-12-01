--!strict
-- Thin, fail-safe wrapper over AnalyticsService (Creator Dashboard > Analytics). Every call is
-- pcall'd and skipped in Studio, so analytics can never break gameplay or flood test data.
--
--   Economy: Soul Points and Ichor sources (kills, purchases) and sinks (the Forge).
--   Funnel "Path": the long-term progression a soul walks, logged once per step per soul:
--     1 Crossed (first spawn) · 2 First kill · 3 Ascended · 4 First Elixir piece · 5 Six pieces ·
--     6 Entered the Rift · 7 GODLIKE

local AnalyticsService = game:GetService("AnalyticsService")
local RunService = game:GetService("RunService")

local Analytics = {}

local ENABLED = not RunService:IsStudio()

Analytics.PATH = {
	Crossed = 1,
	FirstKill = 2,
	Ascended = 3,
	FirstPiece = 4,
	SixPieces = 5,
	EnteredRift = 6,
	Godlike = 7,
}

local function safely(fn: () -> ())
	if not ENABLED then
		return
	end
	local ok, err = (pcall :: any)(fn)
	if not ok then
		warn(`[Analytics] {err}`)
	end
end

-- A currency source (`amount` > 0 earned) or sink (`amount` > 0 spent).
function Analytics.economy(
	player: Player,
	source: boolean,
	currency: "SoulPoints" | "Ichor",
	amount: number,
	balance: number,
	transaction: Enum.AnalyticsEconomyTransactionType,
	sku: string?
)
	if amount <= 0 then
		return
	end
	safely(function()
		AnalyticsService:LogEconomyEvent(
			player,
			if source then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink,
			currency,
			amount,
			balance,
			transaction.Name,
			sku
		)
	end)
end

-- One step of the "Path" progression funnel. Steps are one-shot per soul, so callers log them only
-- when the step is first reached (the profile flag that marks it flips at the same time).
function Analytics.path(player: Player, step: number, name: string)
	safely(function()
		AnalyticsService:LogFunnelStepEvent(player, "Path", nil, step, name)
	end)
end

return Analytics
