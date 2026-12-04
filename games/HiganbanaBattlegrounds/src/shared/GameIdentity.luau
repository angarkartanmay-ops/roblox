--!strict
-- Which Roblox experience this code belongs to. Each game lives in its own Rojo project, and a
-- Rojo server syncs into whatever Studio place connects to it. If this code ever lands in a
-- different game's place, the entry scripts stop here instead of running the wrong game (and,
-- for example, taking over that game's ProcessReceipt).

local GameIdentity = {}

GameIdentity.NAME = "Higanbana Battlegrounds"
GameIdentity.UNIVERSE_ID = 10779204512

-- True when this code may run here: the right universe, or an unpublished local file (GameId 0).
function GameIdentity.check(side: string): boolean
	local id = game.GameId
	if id == 0 or id == GameIdentity.UNIVERSE_ID then
		return true
	end
	local message =
		`[{GameIdentity.NAME}] {side} code is in the wrong experience (GameId {id}, expected {GameIdentity.UNIVERSE_ID}). Not starting. Sync this place from its own Rojo project.`
	warn(message)
	workspace:SetAttribute("WrongGameCode", message)
	return false
end

return table.freeze(GameIdentity)
