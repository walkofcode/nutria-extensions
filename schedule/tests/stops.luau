-- The extension's process can stop between any two calls it makes. Whatever the one it stops
-- at, there is one session, closed once, and what is kept is whole.

local W = require("./_world")
local Zones = require("./_zones")
local TUESDAY = Zones.utc(2026, 6, 2, 12)

-- Does `act` stopping at its first call, then at its second, and so on until it goes through.
-- `after` is told what is left each time, once the extension has started again.
local function at_each_call(t, prepare, act, after)
	for n = 1, 500 do
		local w = W.new(t)
		prepare(w)
		w.stop_at = w.calls + n
		local through = pcall(act, w)
		local stopped = w.calls >= w.stop_at
		w.stop_at = nil
		w.run("on_start", {})
		after(w, `stopped at call {n}`)
		if through and not stopped then
			return n
		end
	end
	error("it never went through")
end

local function finish(w)
	w.last().how = "finished"
	w.run("settled", { event = "chat.settled", chat = w.last().chat, once = w.last().once, how = "finished", said = "All tidy" })
end

return {
	["between writing the occasion and starting: one session"] = function(t)
		local calls = at_each_call(t, function(w)
			w.add()
			w.now = TUESDAY
		end, function(w)
			w.run("look", {})
		end, function(w, what)
			w.minutes(2)
			t.equal(#w.order, 1, what)
			t.equal(w.last().options.due, TUESDAY, what)
			t.equal(w.get("live:t1").run.how, "going", what)
			t.equal({ #w.get("runs:t1"), w.get("runs:t1")[1].how }, { 1, "going" }, what)
			finish(w)
			t.equal(w.closed, { "c1" }, what)
		end)
		t.ok(calls > 15)
	end,
	["between the end and closing: closed, with its summary"] = function(t)
		at_each_call(t, function(w)
			w.add()
			w.look(TUESDAY)
		end, finish, function(w, what)
			-- Nutria tells it again until it ends without an error.
			finish(w)
			t.equal(w.closed[1], "c1", what)
			t.equal(w.get("runs:t1")[1].how, "finished", what)
			t.equal(w.get("said:t1")[w.last().once], "All tidy", what)
			t.equal(w.get("live:t1").run, nil, what)
		end)
	end,
	["while a third failure is told: it is off, and said"] = function(t)
		local function fail(w)
			w.last().how = "failed"
			w.run("settled", { event = "chat.settled", chat = w.last().chat, once = w.last().once, how = "failed", said = "no" })
		end
		at_each_call(t, function(w)
			w.add()
			for day = 0, 2 do
				w.look(TUESDAY + day * 86400)
				if day < 2 then
					fail(w)
				end
			end
		end, fail, function(w, what)
			fail(w)
			t.equal(w.get("task:t1").state, "failed", what)
			local said = 0
			for _, text in w.needs do
				said += if string.find(text, "turned off", 1, true) then 1 else 0
			end
			t.ok(said >= 1, what)
		end)
	end,
	["while a task is added, edited or removed: nothing is left over"] = function(t)
		local function whole(w, what)
			local texts, tasks = 0, 0
			for key in w.kept do
				if string.sub(key, 1, 5) == "text:" then
					texts += 1
				elseif string.sub(key, 1, 5) == "task:" then
					tasks += 1
					local task = w.get(key)
					t.ok(w.get(task.text), what)
					t.equal(task.on, task.v, what)
				end
			end
			t.equal(texts, tasks, what)
			local sized = 0
			for _ in (w.get("sizes") or {}).tasks or {} do
				sized += 1
			end
			t.equal(sized, tasks, what)
		end
		at_each_call(t, function() end, function(w)
			w.add()
		end, whole)
		at_each_call(t, function(w)
			w.add()
		end, function(w)
			w.tool("edit", { id = "t1", text = "Other", when = { kind = "every", hours = 2 } })
		end, whole)
		at_each_call(t, function(w)
			w.add()
			w.look(TUESDAY)
			finish(w)
		end, function(w)
			w.tool("remove", { id = "t1" })
		end, whole)
	end,
	["while it is turned on: what passed while it was off is not run"] = function(t)
		at_each_call(t, function(w)
			w.add()
			w.tool("pause", { id = "t1" })
			w.now = TUESDAY + 600
		end, function(w)
			w.tool("resume", { id = "t1", version = 1 })
		end, function(w, what)
			w.minutes(3)
			t.equal(#w.order, 0, what)
		end)
	end,
	["while a change of zone is worked out: the next minute does the rest"] = function(t)
		local hour = 3600
		-- At 13:00 UTC the zone is another: one task is due, and all have their next hour to work
		-- out again. Going west, the first ran at 08:00 and meets 08:00 again two hours later.
		-- Going east, the second's next hour comes before the one it had.
		local moved = TUESDAY + hour
		local function finish_all(w)
			for _, one in w.order do
				if one.how == "going" then
					w.settle(one, "finished", "All tidy")
				end
			end
		end
		local function prepared(from, to)
			local w = W.new(t, { zone = from })
			w.most_open, w.most_day = 10, 100
			for _, when in {
				{ kind = "days", at = { "08:00" } },
				{ kind = "days", at = { "09:30", "18:00" } },
				{ kind = "every", hours = 1 },
				{ kind = "month", day = 2, at = "10:00" },
				{ kind = "once", date = "2026-06-02", at = "11:00" },
			} do
				w.add({ when = when })
			end
			w.look(TUESDAY)
			finish_all(w)
			w.zone = to
			w.now = moved
			return w
		end
		-- How many have their next hour in the new zone, of how many that have one.
		local function worked_out(w)
			local done, all = 0, 0
			for n = 1, 5 do
				local live = w.get("live:t" .. n)
				if live.next then
					all += 1
					if live.next > w.now and string.find(live.tag, w.zone.name, 1, true) then
						done += 1
					end
				end
			end
			return done, all
		end
		-- What a day after it leaves: each session by its occasion, and how each run went.
		local function a_day_on(w)
			finish_all(w)
			for half = 1, 48 do
				w.look(moved + half * hour / 2)
				finish_all(w)
			end
			local started, went = {}, {}
			for _, one in w.order do
				t.equal(started[one.once], nil, "started twice")
				started[one.once] = one.options.due
			end
			for n = 1, 5 do
				local rows = {}
				for _, row in w.get("runs:t" .. n) or {} do
					table.insert(rows, { row.once, row.how, row.why or "", row.late ~= nil })
				end
				went[n] = rows
			end
			return { started = started, went = went, needs = w.needs, closed = #w.closed }
		end

		local function moves(from, to)
			local whole = prepared(from, to)
			whole.look()
			local wanted = a_day_on(whole)
			t.ok(#whole.order > 25)
			for _, rows in wanted.went do
				t.ok(#rows > 0)
				for _, row in rows do
					t.equal(row[2], "finished")
				end
			end

			local half_way = 0
			for n = 1, 500 do
				local what = `cut at call {n}`
				local w = prepared(from, to)
				w.stop_at = w.calls + n
				local through = pcall(w.look)
				local cut = w.calls >= w.stop_at
				w.stop_at = nil
				if not cut then
					t.ok(through and n > 25, what)
					t.ok(half_way > 10, "some cuts left a part done")
					return
				end
				local done, all = worked_out(w)
				if done > 0 and done < all then
					half_way += 1
				end
				w.look(moved + 60)
				done, all = worked_out(w)
				t.equal(done, all, what)
				t.equal(a_day_on(w), wanted, what)
			end
			error("it never went through")
		end
		moves(Zones.new_york, Zones.los_angeles)
		moves(Zones.los_angeles, Zones.new_york)
	end,
}
