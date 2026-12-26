-- In Nutria's own host: each handler the manifest names is there, a stop loses nothing, and the
-- most tasks there can be are looked at and drawn within what a script may take.

local W = require("./_world")

-- Hours that hold the moment `ago` minutes back, in the zone the host's world is in.
local function hour(now, ago)
	return os.date("!%H:%M", now - ago * 60)
end

return {
	["a task from its writing to its summary, stopping after each step"] = function(t)
		local w = W.hosted(t)
		local answer = w.run("tool_add", {
			args = { name = "Tidy", project = "sample", text = "Tidy the notes", when = { kind = "every", hours = 1, first = "00:00" } },
			account = "default",
		})
		t.equal(answer.state, "on")
		w.restart()
		-- As if it had been looked at last two hours ago.
		local live = w.get("live:t1")
		live.seen = w.now - 7200
		live.next = nil
		w.api["storage.set"]({ key = "live:t1", value = live })
		local task = w.get("task:t1")
		task.made = w.now - 7200
		w.api["storage.set"]({ key = "task:t1", value = task })
		w.run("look", {})
		t.equal(#w.order, 1)
		t.contains(w.order[1].options.message, "Tidy the notes")
		w.restart()
		w.run("look", {})
		t.equal(#w.order, 1)
		w.settle(w.order[1], "finished", "All tidy")
		w.restart()
		local shown = w.run("tool_show", { args = { id = "t1" }, account = "default" })
		t.contains(t.json(shown), "All tidy")
		t.equal(w.closed, { "c1" })
	end,
	["200 tasks, all due"] = function(t)
		local w = W.hosted(t)
		for n = 1, 200 do
			w.run("tool_add", {
				args = { name = "Task " .. n, project = "sample", text = "Tidy", when = { kind = "days", at = { hour(w.now, 5) } } },
				account = "default",
			})
		end
		w.run("look", {})
		for n = 1, 200 do
			local live = w.get("live:t" .. n)
			live.seen, live.next = w.now - 600, nil
			w.api["storage.set"]({ key = "live:t" .. n, value = live })
			local task = w.get("task:t" .. n)
			task.made = w.now - 86400
			w.api["storage.set"]({ key = "task:t" .. n, value = task })
		end
		w.run("look", {})
		t.equal(#w.order, 3)
		-- With nothing to start it still looks at every one.
		w.run("look", {})
		t.equal(#w.order, 3)
		local win = w.window()
		t.ok(win.shows("Task 1"))
		t.equal(#w.run("tool_list", { args = {}, account = "default" }).tasks, 200)
	end,
}
