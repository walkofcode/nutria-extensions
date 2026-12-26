-- Nutria as Schedule sees it, by its promise: storage that is written only over what was read,
-- sessions that one occasion starts once, their limits, a restored backup, and the time. The
-- extension runs here with the clock the test says, or in Nutria's own host with `W.hosted`.

local Zones = require("./_zones")
local W = {}

local STORAGE = 16 * 1024 * 1024

function W.new(t, with)
	with = with or {}
	local w = {
		now = with.now or Zones.utc(2026, 6, 1, 12),
		zone = with.zone or Zones.new_york,
		projects = with.projects or { { project = "sample", id = "p1", enabled = true }, { project = "other", id = "p2", enabled = true } },
		kept = {},
		bytes = 0,
		sessions = {},
		order = {},
		closed = {},
		needs = {},
		published = {},
		logs = {},
		calls = 0,
		most_open = 3,
		most_day = 20,
	}

	-- What is kept is read far more than written: its text for its size and to compare it, and
	-- its value, copied out, for whoever reads it.
	local values = {}
	local copy = require("../store").copy
	local function put(key, value)
		local text = if value == nil then nil else t.json(value)
		local old = w.kept[key]
		local bytes = w.bytes - (if old then #old + #key + 64 else 0) + (if text then #text + #key + 64 else 0)
		if text and (bytes > STORAGE or w.full) then
			error("schedule keeps the most it may")
		end
		w.bytes = bytes
		w.kept[key] = text
		values[key] = copy(value)
	end

	local function open_now()
		local n = 0
		for _, one in w.sessions do
			if one.how == "going" or one.how == "needs_you" then
				n += 1
			end
		end
		return n
	end

	local api = {}
	w.api = api
	api["storage.get"] = function(a)
		return copy(values[a.key])
	end
	api["storage.set"] = function(a)
		put(a.key, a.value)
	end
	api["storage.replace"] = function(a)
		local now = w.kept[a.key]
		if (if a.was == nil then nil else t.json(a.was)) ~= now then
			return false
		end
		put(a.key, a.value)
		return true
	end
	api["storage.delete"] = function(a)
		put(a.key, nil)
	end
	api["storage.keys"] = function()
		local keys = {}
		for key in w.kept do
			table.insert(keys, key)
		end
		table.sort(keys)
		return keys
	end
	api.projects = function()
		return w.projects
	end
	api.account = function()
		return { id = "default", name = "Default" }
	end
	api.log = function(a)
		table.insert(w.logs, a.line)
	end
	api["time.at"] = function(a)
		return w.zone.at(a.seconds)
	end
	api["time.of"] = function(a)
		return w.zone.of(a.options)
	end
	api["needs_you.add"] = function(a)
		w.made_items = (w.made_items or 0) + 1
		local id = "n" .. w.made_items
		w.needs[id] = a.text
		return id
	end
	api["needs_you.done"] = function(a)
		if not w.needs[a.item] then
			error("it is settled already")
		end
		w.needs[a.item] = nil
	end
	api["ui.publish"] = function(a)
		w.published[a.key .. " " .. t.json(a.scope)] = a.tree
	end
	api["chats.choices"] = function()
		return {
			agents = {
				{ id = "claude", name = "Claude", models = { { id = "big", name = "Big", efforts = { "low", "high" } }, { id = "small", name = "Small", efforts = { "low" } } } },
				{ id = "codex", name = "Codex", models = { { id = "one", name = "One", efforts = { "medium" } } } },
			},
			defaults = { agent = "claude", model = w.model or "big", effort = "high", mode = "auto" },
		}
	end
	api["chats.start"] = function(a)
		local o = a.options
		if w.break_start then
			error("the server is stopping")
		end
		local before = w.sessions[o.once]
		if before then
			return { chat = before.chat }
		end
		if w.held then
			return { code = "held", reason = "a backup was restored" }
		elseif w.continued_at and o.due <= w.continued_at then
			return { code = "before_restore", reason = "due before the backup", continued_at = w.continued_at }
		elseif w.refuse then
			return { code = w.refuse, reason = "refused" }
		elseif open_now() >= w.most_open then
			return { code = "open_limit", reason = "three are going" }
		elseif #w.order >= w.most_day then
			return { code = "day_limit", reason = "20 in 24 hours", retry_at = w.now + 7200 }
		end
		local one = { chat = `c{#w.order + 1}`, once = o.once, how = "going", options = o, at = w.now }
		w.sessions[o.once] = one
		table.insert(w.order, one)
		return { chat = one.chat }
	end
	api["chats.close"] = function(a)
		local chat = a.options.chat
		for _, one in w.order do
			if one.chat == chat then
				if one.wrote or one.how ~= "finished" then
					return false
				end
				table.insert(w.closed, chat)
				return true
			end
		end
		return false
	end

	-- What stands between the extension and Nutria: a stop at the `stop_at`th call, which every
	-- later one meets too, and what a test does as a call is made.
	local function guarded(name, given)
		w.calls += 1
		if w.stop_at and w.calls >= w.stop_at then
			error("stopped", 0)
		end
		if w.before then
			w.before(name, given)
		end
		return api[name](given)
	end

	local names = {
		["storage.get"] = { "key" },
		["storage.set"] = { "key", "value" },
		["storage.replace"] = { "key", "was", "value" },
		["storage.delete"] = { "key" },
		["storage.keys"] = {},
		projects = {},
		account = {},
		log = { "line" },
		["time.at"] = { "seconds" },
		["time.of"] = { "options" },
		["needs_you.add"] = { "text" },
		["needs_you.done"] = { "item" },
		["ui.publish"] = { "key", "scope", "tree" },
		["chats.choices"] = { "project" },
		["chats.start"] = { "options" },
		["chats.close"] = { "options" },
	}
	local nutria = {}
	for name, args in names do
		local f = function(...)
			local given = {}
			for i, arg in args do
				given[arg] = (select(i, ...))
			end
			return guarded(name, given)
		end
		local group, short = string.match(name, "^(.*)%.(.*)$")
		if group then
			nutria[group] = nutria[group] or {}
			nutria[group][short] = f
		else
			nutria[name] = f
		end
	end

	function w.run(handler, input)
		_G.nutria = nutria
		local Clock = require("../clock")
		Clock.read = function()
			return Clock.over(w.now, nutria.time.at, nutria.time.of)
		end
		return require("../handlers")[handler](input)
	end

	-- The look of a minute, at `moment` if given.
	function w.look(moment)
		w.now = moment or w.now
		w.run("look", {})
	end
	-- Looks each minute for `minutes`.
	function w.minutes(minutes)
		for _ = 1, minutes do
			w.look(w.now + 60)
		end
	end
	function w.settle(one, how, said)
		one.how = how
		w.run("settled", { event = "chat.settled", chat = one.chat, once = one.once, how = how, said = said or "" })
	end
	function w.last()
		return w.order[#w.order]
	end
	function w.get(key)
		return copy(values[key])
	end

	-- The user's window: a press of the action at `key`, wherever it is in what was drawn.
	local function find(node, key)
		if node.key == key then
			return node
		end
		for _, child in node.children or {} do
			local found = find(child, key)
			if found then
				return found
			end
		end
		return nil
	end
	w.find = find
	function w.window()
		local win = { scope = { kind = "project", project = "sample" } }
		function win.call(handler, args, values)
			local answer = w.run(handler, { args = args, values = values, scope = win.scope, window = win.window })
			win.window, win.tree = answer.window, answer.tree
			return win.tree
		end
		function win.press(key, values)
			local node = find(win.tree, key)
			if not node then
				error("no control " .. key, 2)
			end
			local action = node.action or node.submit
			if action["do"] == "confirm" then
				action = action.action
			end
			return win.call(action.handler, action.args, values)
		end
		function win.shows(text)
			return string.find(t.json(win.tree), text, 1, true) ~= nil
		end
		win.call("browse", { view = "list" })
		return win
	end
	function w.tool(name, args, chat)
		return w.run("tool_" .. name, { args = args, account = "default", chat = chat })
	end
	function w.add(more)
		local args = { name = "Tidy", project = "sample", text = "Tidy the notes", when = { kind = "days", at = { "08:00" } } }
		for key, value in more or {} do
			args[key] = value
		end
		return w.tool("add", args)
	end
	return w
end

-- The same, with the extension in Nutria's own host: its limits, its manifest and its clock,
-- which is this machine's.
function W.hosted(t)
	local w = W.new(t, { now = os.time(), zone = Zones.fixed("Etc/UTC", 0) })
	function w.restart()
		w.now = os.time()
		w.run = t.start({ answers = w.api }).run
	end
	w.restart()
	return w
end

W.agent = { id = "c9", project = "sample", project_id = "p1" }
W.other_agent = { id = "c8", project = "other", project_id = "p2" }

return W
