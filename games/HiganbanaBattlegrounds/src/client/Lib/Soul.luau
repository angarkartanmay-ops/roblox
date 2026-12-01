--!strict
-- The client's copy of its saved soul (ProfileSync) and of the shared boards (Boards), with change
-- listeners. Read-only mirrors: the server owns every number; UI only displays and sends requests.

local Remotes = require("./Remotes")

local Soul = {}

export type Entry = { userId: number, name: string, score: number }

Soul.profile = nil :: { [string]: any }?
Soul.boards = {
	round = {} :: { Entry },
	daily = {} :: { Entry },
	allTime = {} :: { Entry },
	godlike = {} :: { [string]: number },
	roundId = 0,
	phase = "fight",
	endsAt = 0,
}

local profileListeners: { () -> () } = {}
local boardListeners: { () -> () } = {}
local resultListeners: { (any) -> () } = {}

function Soul.onProfile(listener: () -> ())
	table.insert(profileListeners, listener)
	if Soul.profile then
		task.spawn(listener)
	end
end

function Soul.onBoards(listener: () -> ())
	table.insert(boardListeners, listener)
end

function Soul.onResults(listener: (any) -> ())
	table.insert(resultListeners, listener)
end

function Soul.isGodlike(userId: number): boolean
	local untilTime = Soul.boards.godlike[tostring(userId)]
	return untilTime ~= nil and untilTime > os.time()
end

function Soul.request(action: string, a: any?)
	Remotes.Request:FireServer(action, a)
end

local function fireAll(list: { () -> () })
	for _, listener in list do
		task.spawn(listener)
	end
end

Remotes.ProfileSync.OnClientEvent:Connect(function(data: any)
	if type(data) == "table" then
		Soul.profile = data
		fireAll(profileListeners)
	end
end)

Remotes.Boards.OnClientEvent:Connect(function(kind: any, data: any)
	if type(data) ~= "table" then
		return
	end
	local boards = Soul.boards
	if kind == "boards" then
		boards.round = data.round or boards.round
		boards.daily = data.daily or boards.daily
		boards.allTime = data.allTime or boards.allTime
		boards.godlike = data.godlike or boards.godlike
		boards.roundId = data.roundId or boards.roundId
		boards.phase = data.phase or boards.phase
		boards.endsAt = data.endsAt or boards.endsAt
	elseif kind == "round" then
		boards.round = data.round or boards.round
		boards.roundId = data.roundId or boards.roundId
	elseif kind == "results" then
		for _, listener in resultListeners do
			task.spawn(listener, data)
		end
	end
	fireAll(boardListeners)
end)

return Soul
