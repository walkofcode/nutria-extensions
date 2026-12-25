-- A list drawn by pages, and published only when it changed.

local json = require("./json")
local pair = require("./words").pair

-- The rows a page holds before the rest of its list is asked for.
local SHOWN = 50

-- What the rows of one tree may take: within a tree's limits (256 KiB, 2,000 nodes), with room
-- for the rest of it. Rows past it are asked for as the rest of their list.
local TREE_BYTES = 200 * 1024

local TREE_NODES = 1800

-- A fresh budget for the rows of one tree, which its lists share.
local function budget()
	return { bytes = TREE_BYTES, nodes = TREE_NODES }
end

-- The rows of `list` after the first `after`, `SHOWN` of them at most and as many as `room`
-- holds (taking from it), then the rest of it to ask for. `row` draws an item in one node, and
-- `more` gives the action that asks for the rows after the first `n`.
local function rows(list, after, room, row, more)
	local out = {}
	local n = after
	while n < #list and n < after + SHOWN do
		local r = row(list[n + 1])
		local bytes = #json.encode(r) + 1
		if room.nodes < 1 or bytes > room.bytes then
			break
		end
		room.nodes -= 1
		room.bytes -= bytes
		table.insert(out, r)
		n += 1
	end
	if n < #list then
		table.insert(out, {
			t = "more",
			key = "more",
			title = pair(`{#list - n} more`, `{#list - n} más`),
			action = more(n),
		})
	end
	return out
end

-- Each account's trees last published, as JSON, by the account's id and then their place.
local shown = {}

-- Publishes `tree` at `key` in `scope`, unless it is what was published there last. `first`,
-- when given, runs before the first time since the extension started. It keeps `shown` in the
-- account's storage: an account removed and added again with the same id has no tree up,
-- whatever was shown, and has no `shown` either.
local function publish(key, scope, tree, first)
	local text = json.encode(tree)
	local id = nutria.account().id
	if not nutria.storage.get("shown") then
		shown[id] = nil
		nutria.storage.set("shown", true)
	end
	local up = shown[id] or {}
	shown[id] = up
	local place = json.encode({ key, scope })
	if text == up[place] then
		return
	end
	if up[place] == nil and first then
		first()
	end
	nutria.ui.publish(key, scope, tree)
	up[place] = text
end

return {
	budget = budget,
	rows = rows,
	publish = publish,
}
