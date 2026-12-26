local H = require("./history")
local Q = require("./queue")
local M = require("./manage")
local handlers = require("./panel")

handlers.receive = Q.receive
handlers.finished = Q.finished
handlers.resume = Q.resume
handlers.expire = M.expire

function handlers.days()
	return { {value="7",label="7"}, {value="30",label="30"}, {value="90",label="90"}, {value="0",label="0"} }
end

function handlers.tool_list(input)
	local a = input.args
	local items, after = H.page(H.destination(a.project), a.text, a.after)
	return {items = items, after = after, storage_warning = H.warning()}
end
handlers.tool_search = handlers.tool_list

local function read(input)
	local row = H.find(H.destination(input.args.project),input.args.id)
	assert(row, "Recording not found")
	return row
end
handlers.tool_read = read

function handlers.tool_transcribe(input)
	Q.retry(read(input))
	return true
end

function handlers.tool_delete(input)
	M.remove(H.destination(input.args.project),input.args)
	return true
end

return handlers
