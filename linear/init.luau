-- Linear: your Linear issues in a panel, to read and change there, and Linear's tools for
-- agents, with the personal API key this machine keeps as the secret `token`. Each module gives
-- the handlers of one part of it.

local Words = require("./words")
local Sync = require("./sync")

local Search = require("./search")
local Account = require("./account")
local List = require("./list")
local Issues = require("./issues")
local handlers = { attach = require("./attach"), filter = Search.filter, search = Search.tool, board = Search.board }
for name, handler in require("./browse").handlers do handlers[name] = handler end

-- Earlier clients without the native picker may still press this control.
function handlers.pick_file()
	return { notice = "Update Nutria to choose a file." }
end

function handlers.render(args)
	local kept = Account.account()
	if not args.window or not kept.name or kept.key_at ~= nutria.secrets.set_at("token") then return nil end
	if args.window.search then return Search.draw(args.window) end
	return List.publish_list(Words.signed_in(kept.name), nutria.storage.get("wait"), Issues.issues(), true)
end

-- Layout belongs to the account. A window's search and page stay local to it.
function handlers.layout(input)
	local view = input.args.view
	if view ~= "columns" and view ~= "stacked" then error("Unknown layout", 0) end
	local kept = Account.account()
	if not kept.name or kept.key_at ~= nutria.secrets.set_at("token") then return nil end
	nutria.storage.set("layout", view)
	List.publish_list(Words.signed_in(kept.name), nutria.storage.get("wait"), Issues.issues())
	if input.window and input.window.search then
		return { window = input.window, tree = Search.draw(input.window) }
	end
end

function handlers.clear_filters()
	return { window = {}, tree = handlers.render({ window = {} }) }
end

-- The sync job's tick.
function handlers.sync(args)
	-- The host runs a single job across all windows, every 15 seconds. Keep
	-- the half-hour team clock independent of the number of visible panels.
	local step = if args.job or args.visible ~= nil then 1 else 4
	local ticks = (nutria.storage.get("quarters") or 0) + step
	nutria.storage.set("quarters", ticks % 4)
	if ticks >= 4 then
		nutria.storage.set("teams_ticks", (nutria.storage.get("teams_ticks") or 0) + 1)
	elseif not args.visible and nutria.storage.get("account")
		and Account.account().key_at == nutria.secrets.set_at("token") then
		return
	end
	Sync.sync(false)
end

-- `linear/sync`: a sync now, which reads the teams again too.
function handlers.sync_now()
	Sync.sync(true)
end

for _, part in { require("./agent"), require("./changes"), require("./forget"), require("./accounts") } do
	for name, handler in part do
		handlers[name] = handler
	end
end

return handlers
