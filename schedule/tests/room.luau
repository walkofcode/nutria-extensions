-- What the extension keeps has a size, and a full history never stops a task.

local W = require("./_world")
local Zones = require("./_zones")
local Store = require("../store")
local TUESDAY = Zones.utc(2026, 6, 2, 12)
local HISTORY = 8 * 1024 * 1024

local function history(w)
	local total = 0
	for key, text in w.kept do
		local kind = string.match(key, "^(%l+):")
		if kind == "runs" or kind == "said" then
			total += #text
		end
	end
	return total
end

-- `tasks` tasks with 50 runs each, whose summaries are 2,000 characters `letter`, the last one
-- shorter so that together they leave no room for another.
local function filled(t, tasks, letter)
	local w = W.new(t)
	w.most_open, w.most_day = 1000, 1000000
	local sizes = { tasks = {}, history = {} }
	for n = 1, tasks do
		local id = "t" .. n
		local rows, texts = {}, {}
		local first = TUESDAY - 60 * 86400 + n
		for i = 50, 1, -1 do
			local at = first + i * 86400
			table.insert(rows, { once = `{id}:{at}`, at = at, how = "finished", chat = `c{n}x{i}`, ended = at + 60, v = 1, cut = true })
		end
		local room = HISTORY // tasks - #t.json(rows)
		local bytes, oldest = 0, nil
		for _, row in rows do
			local left = room - bytes - #row.once - 4
			local letters = math.min(2000, (left - 2) // (Store.size(letter) - 2))
			if letters > 0 then
				texts[row.once] = string.rep(letter, letters)
				bytes += Store.size(texts[row.once]) + #row.once + 4
				row.cut, oldest = nil, row.at
			end
		end
		w.api["storage.set"]({ key = "runs:" .. id, value = rows })
		w.api["storage.set"]({ key = "said:" .. id, value = texts })
		w.api["storage.set"]({ key = "live:" .. id, value = { seen = TUESDAY - 86400 } })
		w.api["storage.set"]({ key = `text:{id}:1`, value = string.rep("x", 16384) })
		w.api["storage.set"]({
			key = "task:" .. id,
			value = { id = id, v = 1, on = 1, state = "on", made = 0, name = "Task " .. n, project = "p1", text = `text:{id}:1`, when = { kind = "days", at = { "08:00" } } },
		})
		sizes.tasks[id] = 16800
		sizes.history[id] = { rows = #t.json(rows), said = bytes, oldest = oldest }
	end
	w.api["storage.set"]({ key = "sizes", value = sizes })
	return w
end

return {
	["a full history: the next run starts, ends and leaves its summary"] = function(t)
		for _, letter in { "x", "語", "\1" } do
			local w = filled(t, 200, letter)
			t.ok(history(w) > HISTORY * 0.95, "it is nearly full")
			w.look(TUESDAY)
			t.equal(#w.order, 200)
			for n = 1, 20 do
				w.settle(w.order[n], "finished", string.rep(letter, 1999) .. "." )
			end
			t.ok(history(w) <= HISTORY + 65536, `{history(w)} bytes`)
			local one = w.order[20]
			local id = string.match(one.once, "^(t%d+)")
			t.equal(string.sub(w.get("said:" .. id)[one.once], -1), ".")
			t.equal(w.get("runs:" .. id)[1].cut, nil)
			t.equal(#w.closed, 20)
			local cut = 0
			for n = 1, 200 do
				for _, row in w.get("runs:t" .. n) do
					cut += if row.cut then 1 else 0
					t.equal(row.cut == nil and row.how == "finished", w.get("said:t" .. n)[row.once] ~= nil)
				end
			end
			t.ok(cut > 0)
		end
	end,
	["the oldest summary goes first, whichever task it is of"] = function(t)
		local w = filled(t, 200, "ñ")
		w.look(TUESDAY)
		local oldest, whose
		for n = 1, 200 do
			local at = w.get("sizes").history["t" .. n].oldest
			if not oldest or at < oldest then
				oldest, whose = at, "t" .. n
			end
		end
		w.settle(w.order[200], "finished", string.rep("ñ", 2000))
		for n = 1, 40 do
			w.settle(w.order[n], "finished", string.rep("ñ", 2000))
		end
		t.equal(w.get("said:" .. whose)[`{whose}:{oldest}`], nil)
		for _, row in w.get("runs:" .. whose) do
			if row.at == oldest then
				t.equal(row.cut, true)
			end
		end
	end,
	["a summary that is refused: the end is kept"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.before = function(name, given)
			if name == "storage.replace" and given.key == "said:t1" then
				error("schedule keeps the most it may")
			end
		end
		w.settle(w.last(), "finished", "All tidy")
		t.equal({ w.get("runs:t1")[1].how, w.get("runs:t1")[1].cut }, { "finished", true })
		t.equal(w.closed, { "c1" })
	end,
	["the size of a text is what it takes as it is stored"] = function(t)
		for _, text in { "plain", 'a "quoted" \\ one', "a\nb\tc\r\b\f", "\0\1\31\127", "ñ語" } do
			t.equal(Store.size(text), #t.json(text))
		end
	end,
	["200 tasks, and 4 MiB in all"] = function(t)
		local w = W.new(t)
		for n = 1, 200 do
			w.add({ text = "x" })
		end
		t.contains(t.fails(w.add, {}), "200 tasks")
		w.tool("edit", { id = "t1", text = "longer than it was" })
		w.tool("remove", { id = "t2" })
		w.add()
		-- A line of quotes takes twice its letters.
		local quotes = W.new(t)
		local why
		for _ = 1, 200 do
			local ok, said = pcall(quotes.add, { text = string.rep('"', 16384) })
			if not ok then
				why = said
				break
			end
		end
		t.contains(tostring(why), "4 MiB")
		t.contains(t.fails(quotes.tool, "edit", { id = "t2", text = string.rep("\1", 16384) }), "4 MiB")
		quotes.tool("edit", { id = "t1", text = "shorter" })
		t.ok(quotes.bytes < 4.1 * 1024 * 1024)
	end,
}
