-- What is seen: the door everyone may read, and the list, a task, a run and the form, drawn
-- only for the window that opened them.

local W = require("./_world")
local Zones = require("./_zones")
local TUESDAY = Zones.utc(2026, 6, 2, 12)


local function published(t, w)
	-- In each project it is on in: a project's section draws nothing published elsewhere.
	local all = {}
	for place, tree in w.published do
		table.insert(all, place)
		t.equal(tree, w.published['schedule/tasks {"project":"sample"}'])
	end
	table.sort(all)
	t.equal(all, { 'schedule/tasks {"project":"other"}', 'schedule/tasks {"project":"sample"}' })
	return w.published[all[1]]
end

return {
	["what is published says nothing of any task, in every state"] = function(t)
		local w = W.new(t)
		w.run("on_start", {})
		local plain = t.json(published(t, w))
		local waits
		local function same(marked, what)
			local now = t.json(published(t, w))
			if marked then
				waits = waits or now
				t.ok(waits ~= plain, what)
				t.equal(now, waits, what)
			else
				t.equal(now, plain, what)
			end
			for _, word in { "Tidy", "notes", "summary words", "sample", "p1", "t1", "c1" } do
				t.ok(not string.find(now, word, 1, true), `{word} in {what}`)
			end
			t.ok(not string.find(now, "%d"), `a number in {what}`)
			t.equal(w.run("render", { scope = { kind = "project", project = "sample" } }), published(t, w))
		end
		w.tool("add", { name = "Tidy", text = "Tidy the notes", when = { kind = "days", at = { "08:00" } } }, W.agent)
		same(true, "waiting")
		w.tool("resume", { id = "t1", version = 1 })
		same(false, "on")
		w.look(TUESDAY)
		same(false, "going")
		w.settle(w.last(), "needs_you", "summary words")
		same(true, "needs an answer")
		w.settle(w.last(), "failed", "summary words")
		same(false, "failed")
		w.settle(w.last(), "finished", "summary words")
		same(false, "finished")
		w.tool("pause", { id = "t1" })
		same(false, "paused")
		w.tool("resume", { id = "t1", version = 1 })
		for _ = 1, 3 do
			w.look(w.now + 86400)
			w.settle(w.last(), "failed", "summary words")
		end
		same(true, "off")
		local win = w.window()
		win.press("t1")
		t.ok(win.shows("Tidy the notes"))
		same(true, "open in a window")
		w.tool("remove", { id = "t1" })
		same(false, "removed")
	end,
	["those that wait come first, then by their next hour"] = function(t)
		local w = W.new(t)
		w.add({ name = "Later", when = { kind = "days", at = { "20:00" } } })
		w.add({ name = "Sooner", when = { kind = "days", at = { "10:00" } } })
		w.add({ name = "Off" })
		w.tool("pause", { id = "t3" })
		w.tool("add", { name = "Asked", text = "x", when = { kind = "days", at = { "08:00" } } }, W.agent)
		local win = w.window()
		local names = {}
		for _, node in win.tree.children do
			if string.match(node.key, "^t%d") then
				table.insert(names, (string.match(node.title.en, "^[^\n]+")))
			end
		end
		t.equal(names, { "Asked", "Sooner", "Later", "Off" })
	end,
	["a row says that the last run failed, until one ends well"] = function(t)
		local w = W.new(t)
		w.add({ name = "Tidy" })
		local function row()
			local one = w.find(w.window().tree, "t1")
			return { one.icon, one.tone or "none" }
		end
		t.equal(row(), { "clock", "none" })
		w.tool("run", { id = "t1", version = 1 })
		w.settle(w.last(), "failed", "It stopped")
		t.equal(row(), { "warning", "warning" })
		w.tool("run", { id = "t1", version = 1 })
		w.settle(w.last(), "finished", "Done")
		t.equal(row(), { "clock", "none" })
	end,
	["a long list is drawn by pages"] = function(t)
		local w = W.new(t)
		for n = 1, 120 do
			w.add({ name = "Task " .. n })
		end
		local win = w.window()
		local more = w.find(win.tree, "more")
		t.equal(more.action.args.after, 50)
		local rows = w.run("more", { args = more.action.args }).tree.children
		t.equal(#rows, 51)
	end,
	["a run shows how it went, its summary and the way to its session"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY + 900)
		w.settle(w.last(), "finished", "All tidy")
		local win = w.window()
		t.ok(win.shows("Last: Finished"))
		win.press("t1")
		win.press("run-t1-" .. TUESDAY)
		t.ok(win.shows("All tidy") and win.shows("15 min late") and win.shows("Finished"))
		t.equal(w.find(win.tree, "session").action, { ["do"] = "chat.open", chat = "c1" })
		-- What the window keeps draws the same again.
		t.equal(w.run("render", { scope = win.scope, window = win.window }), win.tree)
		win.press("back")
		win.press("back")
		t.ok(win.shows("New task"))
	end,
	["a new task is written in two halves, and is on"] = function(t)
		local w = W.new(t)
		local win = w.window()
		win.press("new")
		t.equal(w.find(win.tree, "project").input.value, "p1")
		win.press("first", { name = " ", project = "p1", text = "Tidy", kind = "days" })
		t.ok(win.shows("Give it a name"))
		t.equal(w.find(win.tree, "text").input.value, "Tidy")
		win.press("first", { name = "Notes", project = "p1", text = "Tidy", kind = "days" })
		t.ok(win.shows("As the project: Claude · Big"))
		t.equal(w.run("render", { scope = win.scope, window = win.window }), win.tree)
		local values = { days = { "mon", "fri" }, at = "8:00 and", who = "codex/one", effort = "medium", mode = "auto", late = "skip", worktree = true }
		win.press("second", values)
		t.ok(win.shows("Write each hour as 08:00"))
		t.equal(w.find(win.tree, "who").input.value, "codex/one")
		values.at = "8:00, 14:30"
		win.press("second", values)
		t.ok(win.shows("Mon, Fri · 08:00, 14:30") and win.shows("codex · one · medium"))
		local task = w.get("task:t1")
		t.equal({ task.state, task.when.at, task.late, task.worktree }, { "on", { "08:00", "14:30" }, "skip", true })
		for key in w.kept do
			t.ok(not string.find(key, "draft"), key)
		end
	end,
	["each kind of hours has its own fields"] = function(t)
		for kind, given in {
			every = { { hours = 6, first = "09:00" }, "Every 6 hours from 09:00" },
			month = { { day = 31, at = "09:00" }, "Day 31 of each month" },
			once = { { date = "2026-06-03", at = "09:00" }, "Once" },
		} do
			local w = W.new(t)
			local win = w.window()
			win.press("new")
			win.press("first", { name = "Notes", project = "p1", text = "Tidy", kind = kind })
			for name in given[1] do
				t.ok(w.find(win.tree, name), name)
			end
			win.press("second", given[1])
			t.ok(win.shows(given[2]), given[2])
			-- Opened again it holds what was saved, and saved as it is it changes nothing.
			win.press("edit")
			win.press("first", { name = "Notes", project = "p1", text = "Tidy", kind = kind })
			local form, values = w.find(win.tree, "second"), {}
			for _, node in form.children do
				if node.t == "field" then
					values[node.name] = node.input.value
				end
			end
			win.press("second", values)
			t.equal(w.get("task:t1").v, 1)
		end
	end,
	["leaving the form saves nothing"] = function(t)
		local w = W.new(t)
		w.add()
		local win = w.window()
		win.press("t1")
		win.press("edit")
		win.press("back")
		t.ok(win.shows("What it asks"))
		t.equal(w.get("task:t1").v, 1)
	end,
	["a task that ran once can have its text changed, and be given another date"] = function(t)
		local w = W.new(t)
		w.add({ when = { kind = "once", date = "2026-06-02", at = "08:00" } })
		w.look(TUESDAY)
		w.settle(w.last(), "finished", "ok")
		w.now += 60
		t.equal(w.tool("edit", { id = "t1", text = "New" }).state, "done")
		t.equal(w.tool("edit", { id = "t1", when = { kind = "once", date = "2026-06-03", at = "08:00" } }).state, "on")
		w.look(TUESDAY + 86400)
		t.equal(#w.order, 2)
	end,
	["a text is shown whole, however long"] = function(t)
		local w = W.new(t)
		w.add({ text = string.rep("ñ", 8000) .. "END" })
		local win = w.window()
		win.press("t1")
		local text = ""
		for _, node in w.find(win.tree, "asks").children do
			t.ok(#node.title <= 8192)
			text ..= node.title
		end
		t.equal(text, string.rep("ñ", 8000) .. "END")
	end,
}
