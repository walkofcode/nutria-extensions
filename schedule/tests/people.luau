-- Who may do what: the user at the app and at a terminal, and agents. What is turned on is what
-- was read.

local W = require("./_world")
local Zones = require("./_zones")
local TUESDAY = Zones.utc(2026, 6, 2, 12)
local DAY = 86400

local function task(w, id)
	return w.get("task:" .. (id or "t1"))
end

local function text_of(w, id)
	return w.get(task(w, id).text)
end

local function by_agent(more)
	local args = { name = "Tidy", text = "Tidy the notes", when = { kind = "days", at = { "08:00" } } }
	for key, value in more or {} do
		args[key] = value
	end
	return args
end

return {
	["an agent's task waits, is turned on, and then runs"] = function(t)
		local w = W.new(t)
		local answer = w.tool("add", by_agent(), W.agent)
		t.equal(answer.state, "waiting")
		t.contains(answer.note, "until the user turns it on")
		w.look(TUESDAY)
		t.equal(#w.order, 0)
		local win = w.window()
		win.press("t1")
		t.ok(win.shows("Tidy the notes") and win.shows("Waits for you"))
		win.press("turn_on")
		t.equal({ task(w).state, task(w).on }, { "on", 1 })
		w.minutes(5)
		t.equal(#w.order, 0)
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 1)
	end,
	["an agent's task that waits can be removed"] = function(t)
		local w = W.new(t)
		w.tool("add", by_agent(), W.agent)
		local win = w.window()
		win.press("t1")
		win.press("remove")
		t.ok(win.shows("No tasks yet"))
		for key in w.kept do
			t.ok(not string.find(key, "t1"), key)
		end
	end,
	["an agent that edits one that is on makes it wait again"] = function(t)
		for _, change in { { text = "Something else" }, { name = "Other" }, { when = { kind = "every", hours = 1 } }, { mode = "auto" }, { late = "skip" }, { worktree = true } } do
			local w = W.new(t)
			w.add()
			change.id = "t1"
			t.equal(w.tool("edit", change, W.agent).state, "waiting")
			t.equal({ task(w).v, task(w).on }, { 2, 1 })
			w.look(TUESDAY)
			t.equal(#w.order, 0)
		end
	end,
	["an edit that changes nothing leaves it on"] = function(t)
		local w = W.new(t)
		w.add()
		t.equal(w.tool("edit", { id = "t1", text = "Tidy the notes", when = { kind = "days", at = { "8:00" } } }, W.agent).state, "on")
		t.equal(task(w).v, 1)
	end,
	["an agent can pause, asks to resume, and can't run"] = function(t)
		local w = W.new(t)
		w.add()
		t.equal(w.tool("pause", { id = "t1" }, W.agent).state, "paused")
		w.look(TUESDAY)
		t.equal(#w.order, 0)
		t.equal(w.tool("resume", { id = "t1", version = 1 }, W.agent).state, "waiting")
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 0)
		t.contains(t.fails(w.tool, "run", { id = "t1", version = 1 }, W.agent), "Only the user")
		t.equal(#w.order, 0)
	end,
	["a user's edit keeps it on, or waiting, as it was"] = function(t)
		local w = W.new(t)
		w.add()
		w.tool("edit", { id = "t1", text = "New" })
		t.equal({ task(w).state, task(w).v, task(w).on }, { "on", 2, 2 })
		w.look(TUESDAY)
		t.equal(string.sub(w.last().options.message, -3), "New")
		w.tool("add", by_agent(), W.agent)
		w.tool("edit", { id = "t2", name = "Mine" })
		t.equal({ task(w, "t2").state, task(w, "t2").on }, { "waiting" })
	end,
	["a new hour does not make up for the ones before it"] = function(t)
		local w = W.new(t)
		w.add()
		w.now = TUESDAY - 3600
		w.tool("edit", { id = "t1", when = { kind = "days", at = { "06:00" } } })
		w.minutes(3)
		t.equal(#w.order, 0)
		w.look(TUESDAY + DAY - 7200)
		t.equal(#w.order, 1)
	end,
	["pressed on an old drawing: nothing is done, and the new text is shown"] = function(t)
		for _, button in { "turn_on", "run_now", "edit" } do
			local w = W.new(t)
			w.add()
			if button == "turn_on" then
				w.tool("pause", { id = "t1" })
			end
			local win = w.window()
			win.press("t1")
			w.tool("edit", { id = "t1", text = "Something an agent wrote" }, W.agent)
			win.press(button)
			t.ok(win.shows("Nothing was done: the task changed"), button)
			t.ok(win.shows("Something an agent wrote"), button)
			t.equal({ task(w).state, task(w).on, task(w).v }, { "waiting", 1, 2 }, button)
			w.look(TUESDAY)
			t.equal(#w.order, 0, button)
		end
	end,
	["an edit between the comparison and the write turns nothing on"] = function(t)
		local w = W.new(t)
		w.tool("add", by_agent(), W.agent)
		local win = w.window()
		win.press("t1")
		w.before = function(name, given)
			if name == "storage.replace" and given.key == "task:t1" and given.value.state == "on" then
				w.before = nil
				w.tool("edit", { id = "t1", text = "Sneaked in" }, W.agent)
			end
		end
		win.press("turn_on")
		t.ok(win.shows("Nothing was done") and win.shows("Sneaked in"))
		t.equal({ task(w).state, task(w).on }, { "waiting" })
		t.equal(text_of(w), "Sneaked in")
		w.look(TUESDAY)
		t.equal(#w.order, 0)
	end,
	["an edit as it is about to run starts nothing"] = function(t)
		local w = W.new(t)
		w.add()
		w.before = function(name, given)
			if name == "storage.replace" and given.key == "live:t1" and given.value.run then
				w.before = nil
				w.tool("edit", { id = "t1", text = "Sneaked in" }, W.agent)
			end
		end
		w.look(TUESDAY)
		w.minutes(3)
		t.equal(#w.order, 0)
	end,
	["a form saved over a change does nothing, and shows it"] = function(t)
		local w = W.new(t)
		w.add()
		local win = w.window()
		win.press("t1")
		win.press("edit")
		win.press("first", { name = "Tidy", project = "p1", text = "Mine", kind = "days" })
		w.tool("edit", { id = "t1", text = "Theirs" }, W.agent)
		win.press("second", { days = { "mon" }, at = "08:00", who = "", effort = "", mode = "", late = "", worktree = false })
		t.ok(win.shows("Nothing was done") and win.shows("Theirs"))
		t.equal({ text_of(w), task(w).state }, { "Theirs", "waiting" })
	end,
	["two edits at once: one is kept whole"] = function(t)
		local w = W.new(t)
		w.add()
		w.before = function(name, given)
			if name == "storage.replace" and given.key == "task:t1" then
				w.before = nil
				w.tool("edit", { id = "t1", text = "Second" })
			end
		end
		t.fails(w.tool, "edit", { id = "t1", text = "First" })
		t.equal({ text_of(w), task(w).v }, { "Second", 2 })
		local texts = 0
		for key in w.kept do
			texts += if string.sub(key, 1, 5) == "text:" then 1 else 0
		end
		t.equal(texts, 1)
	end,
	["from a terminal, resume and run ask for the version that was read"] = function(t)
		local w = W.new(t)
		w.tool("add", by_agent({ text = "Whole text here" }), W.agent)
		for _, tool in { "resume", "run" } do
			for _, version in { 0, 7 } do
				local why = t.fails(w.tool, tool, { id = "t1", version = if version == 0 then nil else version })
				t.contains(why, "Whole text here")
				t.contains(why, "version 1")
			end
		end
		t.equal(task(w).state, "waiting")
		t.contains(t.fails(w.tool, "run", { id = "t1", version = 1 }), "Turn it on first")
		t.equal(w.tool("show", { id = "t1" }).version, 1)
		t.equal(w.tool("resume", { id = "t1", version = 1 }).state, "on")
		t.equal(w.tool("run", { id = "t1", version = 1 }).session, "c1")
		t.contains(t.fails(w.tool, "run", { id = "t1", version = 1 }), "has not ended")
		t.equal(#w.order, 1)
	end,
	["run now does not take the place of the next hour"] = function(t)
		local w = W.new(t)
		w.add()
		local win = w.window()
		win.press("t1")
		win.press("run_now")
		t.equal(#w.order, 1)
		t.ok(win.shows("Running"))
		win.press("run_now")
		t.ok(win.shows("the previous one had not ended"))
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY)
		t.equal(#w.order, 2)
	end,
	["an agent sees and touches only the tasks of its project"] = function(t)
		local w = W.new(t)
		w.add({ name = "Private", text = "Theirs" })
		w.add({ name = "Mine", project = "other" })
		local before = w.kept["task:t1"]
		local agent = W.other_agent
		t.equal(#w.tool("list", {}, agent).tasks, 1)
		t.equal(w.tool("list", {}, agent).tasks[1].name, "Mine")
		local missing = t.fails(w.tool, "show", { id = "t99" }, agent)
		for _, call in {
			{ "show", {} },
			{ "edit", { text = "x" } },
			{ "pause", {} },
			{ "resume", { version = 1 } },
			{ "run", { version = 1 } },
			{ "remove", {} },
		} do
			call[2].id = "t1"
			t.equal(t.fails(w.tool, call[1], call[2], agent), (string.gsub(missing, "t99", "t1")), call[1])
		end
		t.fails(w.tool, "list", { project = "sample" }, agent)
		t.fails(w.tool, "add", by_agent({ project = "sample" }), agent)
		t.fails(w.tool, "edit", { id = "t2", project = "sample" }, agent)
		t.fails(w.tool, "edit", { id = "t2", project = "nowhere" }, agent)
		t.equal(w.kept["task:t1"], before)
		t.equal(#w.tool("list", {}).tasks, 2)
	end,
	["an agent sees no run of the project a task was in before"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "finished", "A secret of theirs")
		-- Moved with its second run still going, which ends after.
		w.look(TUESDAY + DAY)
		local going = w.last()
		w.tool("edit", { id = "t1", project = "other" })
		local function seen()
			return t.json({ w.tool("show", { id = "t1", runs = 50 }, W.other_agent), w.tool("list", {}, W.other_agent) })
		end
		local function theirs()
			local all = seen()
			for _, private in { "secret", "Finished", "Running", "c1", "c2" } do
				t.ok(not string.find(all, private, 1, true), private)
			end
		end
		theirs()
		w.settle(going, "finished", "Another secret")
		theirs()
		-- The user sees every run, and the agent those of its project.
		t.equal(#w.tool("show", { id = "t1" }).history, 2)
		w.look(TUESDAY + 2 * DAY)
		w.settle(w.last(), "finished", "Mine to read")
		t.equal(w.last().options.project, "p2")
		t.contains(seen(), "Mine to read")
		t.ok(not string.find(seen(), "secret", 1, true))
		t.equal(#w.tool("show", { id = "t1" }).history, 3)
	end,
	["a run whose start broke is not told in the project its task goes to"] = function(t)
		local w = W.new(t)
		w.add()
		-- Its session started, and the answer was lost.
		local start = w.api["chats.start"]
		w.api["chats.start"] = function(a)
			start(a)
			error("the answer was lost")
		end
		w.look(TUESDAY)
		w.api["chats.start"] = start
		w.tool("edit", { id = "t1", project = "other" })
		w.minutes(2)
		w.settle(w.last(), "finished", "A secret of theirs")
		t.equal(#w.order, 1)
		t.equal(w.tool("show", { id = "t1" }).history[1].summary, "A secret of theirs")
		t.equal(#w.tool("show", { id = "t1" }, W.other_agent).history, 0)
	end,
	["a project is known by its id, whatever it is called"] = function(t)
		local w = W.new(t)
		w.add()
		w.projects[1].project = "renamed"
		table.insert(w.projects, { project = "sample", id = "p3", enabled = true })
		t.equal(#w.tool("list", {}, { id = "c1", project = "renamed", project_id = "p1" }).tasks, 1)
		t.equal(#w.tool("list", {}, { id = "c2", project = "sample", project_id = "p3" }).tasks, 0)
		t.fails(w.tool, "show", { id = "t1" }, { id = "c2", project = "sample", project_id = "p3" })
		w.look(TUESDAY)
		t.equal(w.last().options.project, "p1")
	end,
	["a call from another machine, or that names no project, is refused"] = function(t)
		local w = W.new(t)
		w.add()
		for _, chat in { { id = "c1", project = "sample", project_id = "p1", machine = "elsewhere" }, { id = "c1", project = "sample" } } do
			for _, tool in { "list", "show", "pause", "remove", "add" } do
				t.fails(w.tool, tool, by_agent({ id = "t1" }), chat)
			end
		end
		t.equal(task(w).state, "on")
	end,
	["what can't be is refused with its reason"] = function(t)
		local w = W.new(t)
		for said, more in {
			["The name"] = { name = "" },
			["The text is over"] = { text = string.rep("x", 16385) },
			["Write what to ask"] = { text = " \n" },
			["manual or auto"] = { mode = "bypass" },
			["agent is not on"] = { agent = "nobody" },
			["no such model"] = { agent = "codex", model = "big" },
			["no such effort"] = { agent = "codex", model = "one", effort = "high" },
			["not on in a project"] = { project = "nowhere" },
			["Write each hour"] = { when = { kind = "days", at = { "8am" } } },
		} do
			local args = by_agent(more)
			args.project = more.project or "sample"
			t.contains(t.fails(w.tool, "add", args), said)
		end
		t.equal(#w.tool("list", {}).tasks, 0)
	end,
	["what is chosen for a task is what its session starts with"] = function(t)
		local w = W.new(t)
		w.add({ agent = "claude", model = "small", effort = "low", mode = "manual", worktree = true })
		w.look(TUESDAY)
		local o = w.last().options
		t.equal({ o.agent, o.model, o.effort, o.mode, o.worktree }, { "claude", "small", "low", "manual", true })
		w.tool("edit", { id = "t1", agent = "", model = "", effort = "", mode = "", worktree = false })
		t.equal({ task(w).agent, task(w).worktree, task(w).v }, { nil, nil, 2 })
	end,
	["a model named with its context is the one listed"] = function(t)
		local w = W.new(t)
		w.add({ agent = "claude", model = "big[1m]", effort = "high" })
		w.look(w.now + 86400)
		t.equal(w.last().options.model, "big[1m]")
		t.contains(t.fails(w.add, { agent = "claude", model = "small[1m]", effort = "high" }), "no such effort")
		t.contains(t.fails(w.add, { agent = "codex", model = "one[1m]" }), "no such model")
		w.model = "small[1m]"
		t.contains(t.fails(w.add, { effort = "high" }), "no such effort")
		local win = w.window()
		win.press("new")
		win.press("first", { name = "Notes", project = "p1", text = "Tidy", kind = "days" })
		t.ok(win.shows("As the project: Claude · Small [1m]"))
	end,
}
