-- Linear: your Linear issues beside the chats that work on them, read with the personal API key
-- this machine keeps as the secret `token`. Each module gives the handlers of one part of it.

local Sync = require("./sync")

local handlers = {}

-- The sync job's tick.
function handlers.sync()
	nutria.storage.set("teams_ticks", (nutria.storage.get("teams_ticks") or 0) + 1)
	Sync.sync(false)
end

-- `linear/sync`: a sync now, which reads the teams again too.
function handlers.sync_now()
	Sync.sync(true)
end

for _, part in { require("./agent"), require("./changes"), require("./chats"), require("./comments") } do
	for name, handler in part do
		handlers[name] = handler
	end
end

return handlers
