--!strict
-- Ranked rounds on the Far Shore. Every server cuts time into the same 2-minute slots from the Unix
-- clock, so a round id names one slot worldwide and the daily board adds up comparable rounds.
-- Each slot is FIGHT seconds of counted kills, then RESULTS seconds of podium.

local Rounds = {}

Rounds.LENGTH = 120
Rounds.RESULTS = 8
Rounds.FIGHT = Rounds.LENGTH - Rounds.RESULTS
Rounds.DAY = 86400
Rounds.TOP_N = 50 -- the daily Top 50 Ascend
-- ...with at least this many kills today, so one kill on a quiet day is not enough
Rounds.ASCEND_MIN_DAILY = 10
Rounds.PODIUM = 3
-- The Proving, a second road to Ascend for quiet servers: win a round outright with at least
-- PROVING_MIN_KILLS kills (with SAME_VICTIM_CAP that needs two different victims, so two accounts
-- cannot farm it) to earn a Proving Mark; PROVING_MARKS marks Ascend.
Rounds.PROVING_MIN_KILLS = 3
Rounds.PROVING_MARKS = 5
Rounds.SAME_VICTIM_CAP = 2 -- kills of the same soul that count per round (stops alt farming)

export type Phase = "fight" | "results"

function Rounds.id(t: number): number
	return math.floor(t / Rounds.LENGTH)
end

function Rounds.startOf(id: number): number
	return id * Rounds.LENGTH
end

-- Seconds into the current slot.
function Rounds.elapsed(t: number): number
	return t - Rounds.startOf(Rounds.id(t))
end

function Rounds.phase(t: number): Phase
	return if Rounds.elapsed(t) < Rounds.FIGHT then "fight" else "results"
end

-- Seconds left in the current phase.
function Rounds.remaining(t: number): number
	local elapsed = Rounds.elapsed(t)
	if elapsed < Rounds.FIGHT then
		return Rounds.FIGHT - elapsed
	end
	return Rounds.LENGTH - elapsed
end

-- The UTC day number; the daily board's key.
function Rounds.day(t: number): number
	return math.floor(t / Rounds.DAY)
end

function Rounds.dayKey(t: number): string
	return `day_{Rounds.day(t)}`
end

-- "1:05"
function Rounds.clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

export type Entry = { userId: number, name: string, score: number }

-- Sort descending by score, ties by userId (stable across servers), and keep the first `n`.
function Rounds.rank(entries: { Entry }, n: number): { Entry }
	local copy = table.clone(entries)
	table.sort(copy, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.userId < b.userId
	end)
	local out = {}
	for index = 1, math.min(n, #copy) do
		out[index] = copy[index]
	end
	return out
end

-- Is `userId` among the top `n` of an already-ranked list with a positive score?
function Rounds.inTop(ranked: { Entry }, userId: number, n: number): boolean
	for index = 1, math.min(n, #ranked) do
		local entry = ranked[index]
		if entry.userId == userId and entry.score > 0 then
			return true
		end
	end
	return false
end

-- Does today's ranked board Ascend `userId`? Top N with at least ASCEND_MIN_DAILY kills.
function Rounds.ascendsDaily(ranked: { Entry }, userId: number): boolean
	for index = 1, math.min(Rounds.TOP_N, #ranked) do
		local entry = ranked[index]
		if entry.userId == userId then
			return entry.score >= Rounds.ASCEND_MIN_DAILY
		end
	end
	return false
end

-- Does `userId` earn a Proving Mark from this round's ranked list? Only a clear winner does.
function Rounds.earnsMark(ranked: { Entry }, userId: number): boolean
	local first = ranked[1]
	if not first or first.userId ~= userId or first.score < Rounds.PROVING_MIN_KILLS then
		return false
	end
	local second = ranked[2]
	return second == nil or second.score < first.score
end

-- Credit a kill of `victimId` by `killerId` this round. `tally` holds this round's counts (cleared
-- each round). Returns whether the kill counts: the same victim only counts SAME_VICTIM_CAP times.
function Rounds.creditKill(tally: { [string]: number }, killerId: number, victimId: number): boolean
	if killerId == victimId then
		return false
	end
	local key = `{killerId}:{victimId}`
	local count = (tally[key] or 0) + 1
	tally[key] = count
	return count <= Rounds.SAME_VICTIM_CAP
end

return table.freeze(Rounds)
