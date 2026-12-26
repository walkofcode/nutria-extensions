-- What a task goes through: its hour, how its session ended, and what stops it from starting.

local W = require("./_world")
local Zones = require("./_zones")
local utc = Zones.utc

-- Tuesday 2 June at 08:00 in New York, the first hour after a world's start.
local TUESDAY = utc(2026, 6, 2, 12)
local DAY = 86400

local function rows(w, id)
	return w.get("runs:" .. (id or "t1")) or {}
end

local function needs(w)
	local out = {}
	for _, text in w.needs do
		table.insert(out, text)
	end
	return out
end

return {
	["a task starts at its hour, once"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY - 60)
		t.equal(#w.order, 0)
		w.look(TUESDAY)
		w.minutes(3)
		t.equal(#w.order, 1)
		local o = w.last().options
		t.equal({ o.project, o.title, o.due }, { "p1", "Tidy", TUESDAY })
		t.contains(o.message, "nobody is looking")
		t.contains(o.message, "in a form")
		t.contains(o.message, "last message is the summary")
		t.equal(string.sub(o.message, -14), "Tidy the notes")
		t.equal(rows(w)[1].how, "going")
		t.equal(rows(w)[1].late, nil)
	end,
	["it ends well: its summary stays and its session closes"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.now += 600
		w.settle(w.last(), "finished", "  All tidy.\n")
		t.equal(w.closed, { "c1" })
		t.equal(w.get("said:t1")[w.last().once], "All tidy.")
		t.equal({ rows(w)[1].how, rows(w)[1].ended }, { "finished", TUESDAY + 600 })
		t.equal(w.get("live:t1").run, nil)
		t.equal(needs(w), {})
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 2)
	end,
	["it needs an answer: it stays open, and the next hour is skipped and said"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "needs_you", "Which one?")
		t.equal(w.closed, {})
		t.equal(rows(w)[1].how, "needs_you")
		t.equal(needs(w), {})
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 1)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "skipped", "previous" })
		w.settle(w.last(), "finished", "Done")
		t.equal({ rows(w)[2].how, w.closed[1] }, { "finished", "c1" })
	end,
	["it fails: one line in Needs you, with its name and nothing of its text"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "failed", "out of quota")
		w.settle(w.last(), "failed", "out of quota")
		t.equal(#needs(w), 1)
		t.contains(needs(w)[1], "Tidy")
		t.ok(not string.find(needs(w)[1], "notes") and not string.find(needs(w)[1], "quota"))
		t.equal(w.closed, {})
		t.equal(w.get("said:t1")[w.last().once], "out of quota")
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 2)
		w.settle(w.last(), "finished", "ok")
		t.equal(needs(w), {})
		t.equal(w.get("live:t1").fails, nil)
	end,
	["three failures in a row turn it off, and say so"] = function(t)
		local w = W.new(t)
		w.add()
		for day = 0, 2 do
			w.look(TUESDAY + day * DAY)
			w.settle(w.last(), "failed", "no")
		end
		t.equal(w.get("task:t1").state, "failed")
		t.equal(#needs(w), 1)
		t.contains(needs(w)[1], "turned off")
		w.look(TUESDAY + 5 * DAY)
		t.equal(#w.order, 3)
		w.tool("resume", { id = "t1", version = 1 })
		t.equal(needs(w), {})
		w.minutes(5)
		t.equal(#w.order, 3)
		w.look(TUESDAY + 6 * DAY)
		t.equal(#w.order, 4)
		w.settle(w.last(), "failed", "no")
		t.equal(w.get("task:t1").state, "on")
	end,
	["someone closes it: it is said, and it is no failure"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "closed", "")
		t.equal(rows(w)[1].how, "closed")
		t.equal(w.get("live:t1").run, nil)
		t.equal(needs(w), {})
	end,
	["closing one that finished changes nothing of how it went"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "finished", "Good")
		w.settle(w.last(), "closed", "")
		t.equal(rows(w)[1].how, "finished")
		t.equal(w.get("said:t1")[w.last().once], "Good")
	end,
	["one that failed and was gone on with can finish"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "failed", "no")
		w.settle(w.last(), "needs_you", "?")
		w.look(TUESDAY + DAY)
		t.equal(rows(w)[1].why, "previous")
		w.settle(w.last(), "finished", "yes")
		t.equal(rows(w)[2].how, "finished")
		t.equal(w.get("live:t1").fails, nil)
	end,
	["a machine off for three days runs it once, and says how late"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY + 3 * DAY + 7200)
		w.minutes(2)
		t.equal(#w.order, 1)
		t.equal(w.last().options.due, TUESDAY + 3 * DAY)
		t.equal(rows(w)[1].late, 7200)
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY + 4 * DAY)
		t.equal(#w.order, 2)
	end,
	["five minutes are not late, and six are"] = function(t)
		for minutes, late in { [5] = false, [6] = true } do
			local w = W.new(t)
			w.add()
			w.look(TUESDAY + minutes * 60)
			t.equal(rows(w)[1].late ~= nil, late)
		end
	end,
	["a task can skip an hour that is more than an hour late"] = function(t)
		local w = W.new(t)
		w.add({ late = "skip" })
		w.look(TUESDAY + 3601)
		t.equal(#w.order, 0)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "skipped", "late" })
		w.look(TUESDAY + DAY + 3600)
		t.equal(#w.order, 1)
	end,
	["a laptop that changes zone keeps the hour, and not the same one twice"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "finished", "ok")
		w.zone = Zones.los_angeles
		-- 08:00 there is 15:00 UTC, three hours after it ran.
		w.look(utc(2026, 6, 2, 15))
		w.minutes(3)
		t.equal(#w.order, 1)
		w.look(utc(2026, 6, 3, 12))
		t.equal(#w.order, 1)
		w.look(utc(2026, 6, 3, 15))
		t.equal(#w.order, 2)
		w.settle(w.last(), "finished", "ok")
		w.zone = Zones.madrid
		w.look(utc(2026, 6, 4, 6))
		t.equal(w.last().options.due, utc(2026, 6, 4, 6))
	end,
	["a clock moved back starts nothing twice, and does not stop the task"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY + 600)
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY - 600)
		w.look(TUESDAY)
		w.minutes(3)
		t.equal(#w.order, 1)
		t.equal(w.get("live:t1").run, nil)
		-- It was a year ahead, and is right again.
		w.look(TUESDAY + 366 * DAY)
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY + 2 * DAY - 60)
		w.look(TUESDAY + 2 * DAY)
		t.equal(#w.order, 3)
	end,
	["with three going it waits, says why, and starts when there is room"] = function(t)
		local w = W.new(t)
		w.most_open = 0
		w.add()
		w.look(TUESDAY)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "waiting", "open_limit" })
		w.minutes(20)
		t.equal(#w.order, 0)
		t.equal(#rows(w), 1)
		w.most_open = 3
		w.minutes(1)
		t.equal(#w.order, 1)
		t.equal({ rows(w)[1].how, rows(w)[1].late }, { "going", 21 * 60 })
	end,
	["after an hour without room it is skipped"] = function(t)
		local w = W.new(t)
		w.most_open = 0
		w.add()
		w.look(TUESDAY)
		w.minutes(59)
		t.equal(rows(w)[1].how, "waiting")
		w.minutes(1)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "skipped", "open_limit" })
		w.most_open = 3
		w.minutes(5)
		t.equal(#w.order, 0)
	end,
	["three tasks that failed leave their places, and a fourth starts at its hour"] = function(t)
		local w = W.new(t)
		for n = 1, 3 do
			w.add({ name = "Task " .. n })
		end
		w.look(TUESDAY)
		t.equal(#w.order, 3)
		for _, one in table.clone(w.order) do
			w.settle(one, "failed", "no")
		end
		w.add({ name = "Fourth", when = { kind = "days", at = { "09:00" } } })
		w.look(TUESDAY + 3600)
		t.equal(w.last().options.title, "Fourth")
	end,
	["twenty in a day: it is skipped, and said once"] = function(t)
		local w = W.new(t)
		w.most_day = 0
		w.add({ when = { kind = "every", hours = 1, first = "09:00" } })
		w.look(TUESDAY)
		w.look(TUESDAY + 3600)
		t.equal({ rows(w)[1].why, rows(w)[2].why, #rows(w) }, { "day_limit", "day_limit", 2 })
		t.equal(#needs(w), 1)
		w.minutes(10)
		t.equal(#rows(w), 2)
		w.most_day = 20
		w.look(TUESDAY + 7200)
		t.equal(needs(w), {})
		t.equal(#w.order, 1)
	end,
	["an agent that is not there is a failure with its reason"] = function(t)
		local w = W.new(t)
		w.add()
		w.refuse = "agent"
		w.look(TUESDAY)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "failed", "agent" })
		t.equal(#needs(w), 1)
		w.minutes(3)
		t.equal(#rows(w), 1)
	end,
	["a start that breaks is tried again as the same one, for an hour"] = function(t)
		local w = W.new(t)
		w.add()
		w.break_start = true
		w.look(TUESDAY)
		w.minutes(2)
		w.break_start = false
		w.minutes(1)
		t.equal(w.last().options.due, TUESDAY)
		local broken = W.new(t)
		broken.add()
		broken.break_start = true
		broken.look(TUESDAY)
		broken.minutes(60)
		t.equal({ rows(broken)[1].how, rows(broken)[1].why }, { "failed", "error" })
	end,
	["once runs once, and is done"] = function(t)
		local w = W.new(t)
		w.add({ when = { kind = "once", date = "2026-06-02", at = "08:00" } })
		w.look(TUESDAY + 30)
		t.equal({ #w.order, w.get("task:t1").state }, { 1, "done" })
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 1)
	end,
	["one that waits for a place and is given another time runs then, and only then"] = function(t)
		local w = W.new(t)
		w.most_open = 0
		w.add({ when = { kind = "once", date = "2026-06-02", at = "08:00" } })
		w.look(TUESDAY)
		t.equal(rows(w)[1].how, "waiting")
		w.tool("edit", { id = "t1", when = { kind = "once", date = "2026-06-03", at = "08:00" } })
		w.most_open = 3
		w.minutes(3)
		t.equal(#w.order, 0)
		t.equal({ rows(w)[1].how, rows(w)[1].why }, { "skipped", "changed" })
		w.look(TUESDAY + DAY)
		t.equal({ #w.order, w.last().options.due }, { 1, TUESDAY + DAY })
		w.settle(w.last(), "finished", "ok")
		w.look(TUESDAY + 2 * DAY)
		t.equal({ #w.order, w.get("task:t1").state }, { 1, "done" })
	end,
	["one that waits for a place starts with the text it was given meanwhile"] = function(t)
		local w = W.new(t)
		w.most_open = 0
		w.add({ when = { kind = "once", date = "2026-06-02", at = "08:00" } })
		w.look(TUESDAY)
		w.tool("edit", { id = "t1", text = "Something else" })
		w.most_open = 3
		w.minutes(3)
		t.equal(#w.order, 1)
		t.contains(w.last().options.message, "Something else")
	end,
	["given another time as it starts: what started is shown as going"] = function(t)
		local w = W.new(t)
		w.add({ when = { kind = "once", date = "2026-06-02", at = "08:00" } })
		local start = w.api["chats.start"]
		w.api["chats.start"] = function(a)
			local answer = start(a)
			w.api["chats.start"] = start
			w.tool("edit", { id = "t1", when = { kind = "once", date = "2026-06-02", at = "09:00" } })
			w.run("look", {})
			return answer
		end
		w.look(TUESDAY)
		t.equal({ #w.order, rows(w)[1].how, rows(w)[1].chat }, { 1, "going", "c1" })
		w.look(TUESDAY + 3600)
		t.equal({ #w.order, rows(w)[1].why }, { 1, "previous" })
	end,
	["one that goes on for a day is said once, until it ends"] = function(t)
		for _, how in { "finished", "closed", "needs_you" } do
			local w = W.new(t)
			w.add()
			w.look(TUESDAY)
			w.look(TUESDAY + DAY - 60)
			t.equal(needs(w), {})
			w.minutes(3)
			t.equal(#needs(w), 1)
			t.contains(needs(w)[1], "Tidy")
			t.ok(not string.find(needs(w)[1], "notes"))
			t.equal({ #w.order, #w.closed }, { 1, 0 })
			w.settle(w.last(), how, "")
			t.equal({ needs(w), w.made_items }, { {}, 1 }, how)
		end
	end,
	["what passed with the extension off in its project is not missed"] = function(t)
		local w = W.new(t)
		w.add()
		w.projects[1].enabled = false
		w.look(TUESDAY)
		w.projects[1].enabled = true
		w.look(TUESDAY + 3600)
		w.minutes(2)
		t.equal(#w.order, 0)
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 1)
	end,
	["a removed session takes its summary with it"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "finished", "Good")
		w.run("forget", { event = "chat.removed", chat = "c1" })
		t.equal({ rows(w)[1].how, rows(w)[1].gone, rows(w)[1].chat }, { "finished", true })
		t.equal(w.get("said:t1")[w.last().once], nil)
	end,
	["one removed while it runs lets the task go on"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.run("forget", { event = "chat.removed", chat = "c1" })
		t.equal(rows(w)[1].how, "closed")
		w.look(TUESDAY + DAY)
		t.equal(#w.order, 2)
	end,
	["a session whose task was removed is closed when it finishes"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.tool("remove", { id = "t1" })
		w.settle(w.last(), "finished", "ok")
		t.equal(w.closed, { "c1" })
		t.equal(w.get("runs:t1"), nil)
	end,
	["it holds the last fifty runs"] = function(t)
		local w = W.new(t)
		w.most_day = 1000
		w.add({ when = { kind = "every", hours = 1, first = "09:00" } })
		for n = 0, 54 do
			w.look(TUESDAY + n * 3600)
			w.settle(w.last(), "finished", "Run " .. n)
		end
		t.equal(#rows(w), 50)
		local n = 0
		for _ in w.get("said:t1") do
			n += 1
		end
		t.equal(n, 50)
	end,
	["a restored backup: nothing old starts, and the next new hour does"] = function(t)
		-- Monday's backup restored on Friday, with Friday's run already done.
		local friday = TUESDAY + 3 * DAY
		for _, first_look_after in { false, true } do
			local w = W.new(t)
			w.add()
			w.held = true
			if not first_look_after then
				w.look(friday + 1800)
				w.minutes(90)
				t.equal(#w.order, 0)
				t.equal({ #rows(w), rows(w)[1].why }, { 1, "held" })
			end
			w.held, w.continued_at = false, friday + 7200
			w.look(friday + 7260)
			w.minutes(3)
			t.equal(#w.order, 0)
			t.equal({ #rows(w), rows(w)[1].how, rows(w)[1].why, rows(w)[1].from }, { 1, "skipped", "restore", TUESDAY })
			w.look(friday + DAY)
			t.equal({ #w.order, w.last().options.due }, { 1, friday + DAY })
			t.equal(rows(w)[1].how, "going")
		end
	end,
	["the extension turned on a week after Continue starts nothing from before it"] = function(t)
		local w = W.new(t)
		w.add({ when = { kind = "month", day = 5, at = "08:00" } })
		w.continued_at = utc(2026, 6, 5, 13)
		w.look(utc(2026, 6, 12, 13))
		t.equal({ #w.order, rows(w)[1].why }, { 0, "restore" })
		w.look(utc(2026, 7, 5, 12))
		t.equal(#w.order, 1)
	end,
	["held across several hours is one line"] = function(t)
		local w = W.new(t)
		w.add({ when = { kind = "every", hours = 1, first = "09:00" } })
		w.held = true
		w.look(TUESDAY)
		w.look(TUESDAY + 3600)
		w.look(TUESDAY + 7200)
		t.equal(#rows(w), 1)
		w.held, w.continued_at = false, TUESDAY + 7300
		w.look(TUESDAY + 7320)
		t.equal({ #rows(w), rows(w)[1].why }, { 1, "restore" })
	end,
	["told twice that one failed, it is said once"] = function(t)
		local w = W.new(t)
		w.add()
		w.look(TUESDAY)
		w.settle(w.last(), "failed", "no")
		w.settle(w.last(), "failed", "no")
		t.equal(w.made_items, 1)
	end,
	["two looks at once start one session"] = function(t)
		for call = 1, 40 do
			local w = W.new(t)
			w.add()
			w.now = TUESDAY
			local n = 0
			w.before = function()
				n += 1
				if n == call then
					w.before = nil
					w.run("look", {})
				end
			end
			w.run("look", {})
			w.before = nil
			t.equal(#w.order, 1, `at call {call}`)
			local rows = w.get("runs:t1")
			t.equal({ #rows, rows[1].how }, { 1, "going" }, `at call {call}`)
		end
	end,
}
