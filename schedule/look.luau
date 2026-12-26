-- The look of each minute: what is due, and starting it. Each step is written before the next
-- one, so a stop at any point goes on from there: the occasion first, then the start, which
-- names it (`once`), so asking twice gives the same session.
--
-- What is under way of a task, `live`:
--   seen    the last occasion attended, or the moment the task was turned on
--   label   that occasion's date and hour
--   next    the first occasion after it, worked out in the zone `tag`
--   run     the run going: { once, at, from, how, why, first, chat, by_hand, project, timed, long }
--   fails   the runs that failed in a row
--   told    the failure last said in Needs you, and `item` its line there
--   away    the extension was off in the task's project

local Clock = require("./clock")
local Runs = require("./runs")
local Store = require("./store")
local T = require("./tasks")
local When = require("./when")

local L = {}

-- How long a start that Nutria has no place for is tried again.
local TRIED_FOR = 3600

-- Past this a run says how late it was, and past an hour a task may leave it out.
local LATE = 300

local TOO_LATE = 3600

-- Past this a run still going is said, once: it may have stopped where Nutria can't tell.
local LONG = 86400

-- What a session started by a task is told before the task's own text.
local INTRODUCTION = [[This is a scheduled task. It started by itself and nobody is looking at it now.

- If you need an answer or a decision, ask it in a form, never in the text of a message: a question in the text is not seen, and the session closes when you stop.
- When you are done, your last message is the summary that is kept of this run. Say in it what you did and what is left, in the language of the task.

The task:

]]

-- Works out when a task runs next.
function L.plan(id, task, clock)
	local tag = Clock.zone_tag(clock)
	T.keep(id, function(live)
		local seen = live.seen or task.made
		local found, label = When.next(task.when, seen, clock)
		if found and label == live.label then
			-- The same date and hour, met again in another zone: it was attended.
			found = When.next(task.when, found, clock)
		end
		live.next, live.tag = found, tag
		return live
	end)
	if task.when.kind == "once" and not (T.live(id).next) then
		T.set_state(id, "done", { "on" })
	end
end

-- Ends the run under way as one that did not go.
local function over(id, run, how, why, note)
	Runs.put(id, run.once, function(row)
		row = row or { at = run.at, project = run.project }
		row.how, row.why, row.note = how, why, note
		return row
	end)
	T.keep(id, function(live)
		if not live.run or live.run.once ~= run.once then
			return nil
		end
		live.run = nil
		return live
	end)
end

-- Counts a failure and says it once in Needs you. The third in a row turns the task off. It
-- can be told of the same run again, and does what was left to do.
function L.failed(id, once)
	local live = T.keep(id, function(live)
		live.fails = live.fails or {}
		if not table.find(live.fails, once) then
			table.insert(live.fails, once)
		end
		if live.run and live.run.once == once then
			live.run = nil
		end
		return live
	end)
	local task = T.get(id)
	if not live or not task then
		return
	end
	local off = #live.fails >= 3
	if off then
		T.set_state(id, "failed", { "on", "done" })
	end
	if live.told ~= once then
		T.tell(id, if off
			then `Scheduled task “{task.name}” failed three times in a row and was turned off. Open Scheduled to see why.`
			else `Scheduled task “{task.name}” failed. Open Scheduled to see why.`)
		T.keep(id, function(now)
			now.told = once
			return now
		end)
	end
end

-- Says that a run goes on, and that the task does not start again meanwhile. Only the user
-- can tell a session that works from one that never ends, so nothing is done to it.
function L.goes_on(id, run)
	local task = T.get(id)
	if not task then
		return
	end
	T.tell(id, `Scheduled task “{task.name}” has been running for a day. It does not start again until that session ends. Open Scheduled to look at it.`)
	T.keep(id, function(live)
		if not live.run or live.run.once ~= run.once then
			return nil
		end
		live.run.long = true
		return live
	end)
end

-- The day's sessions are used up: it is said once, until there can be more.
local function day_used(retry_at, clock)
	local until_at = retry_at or clock.now + 3600
	local limit = Store.update("limit", function(limit)
		if limit and limit.until_at > clock.now then
			return nil
		end
		return { until_at = until_at }
	end)
	if limit then
		limit.item = nutria.needs_you.add(
			"Scheduled tasks started the most sessions allowed in 24 hours. What is due is skipped until there is room."
		)
		nutria.storage.set("limit", limit)
	end
end

local function day_again(clock)
	local limit = nutria.storage.get("limit")
	if limit and limit.until_at <= clock.now then
		nutria.storage.delete("limit")
		if limit.item then
			pcall(nutria.needs_you.done, limit.item)
		end
	end
end

-- Asks for the session of the run under way, and writes what came of it. Gives why it did not
-- start, when it did not.
function L.attempt(id, clock)
	local run = T.live(id).run
	if not run or (run.how ~= "starting" and run.how ~= "waiting") then
		return nil
	end
	Runs.put(id, run.once, function(row)
		row = row or { at = run.at, project = run.project }
		if row.how and row.how ~= "starting" and row.how ~= "waiting" then
			return nil
		end
		row.how, row.why, row.by_hand = run.how, run.why, run.by_hand
		return row
	end)
	local late = clock.now - run.at
	-- Last, so that nothing changes between these and the start.
	local task = T.get(id)
	if not task then
		return "changed"
	end
	local text = T.text(task)
	local counts = task.state == "on" or task.state == "done"
	if run.by_hand then
		-- What was pressed was one version.
		counts = task.v == run.by_hand
	elseif task.timed ~= run.timed or task.project ~= run.project then
		-- Given another time while it waited, it runs then and not now too. And one that may have
		-- its session already has it in the project the task was in.
		counts = false
	end
	if not text or not counts or not T.may_run(task) then
		over(id, run, "skipped", "changed")
		return "changed"
	elseif task.late == "skip" and late > TOO_LATE and run.why ~= "held" then
		over(id, run, "skipped", "late")
		return "late"
	end
	local ok, answer = pcall(nutria.chats.start, {
		project = task.project,
		title = task.name,
		message = INTRODUCTION .. text,
		once = run.once,
		due = run.at,
		agent = task.agent,
		model = task.model,
		effort = task.effort,
		mode = task.mode,
		worktree = task.worktree,
	})
	if ok and type(answer) == "table" and answer.chat then
		-- Its end may have been told already: then that stands. One left out meanwhile, because
		-- the task changed as it started, did start.
		local left_out = false
		Runs.put(id, run.once, function(row)
			left_out = row ~= nil and row.how == "skipped" and row.why == "changed"
			if not row or (row.how ~= "starting" and row.how ~= "waiting" and not left_out) then
				return nil
			end
			row.how, row.why, row.chat, row.v = "going", nil, answer.chat, task.v
			row.late = if not run.by_hand and late > LATE then late else nil
			return row
		end)
		T.keep(id, function(live)
			if left_out and not live.run then
				live.run = Store.copy(run)
			end
			local now = live.run
			if not now or now.once ~= run.once or (now.how ~= "starting" and now.how ~= "waiting") then
				return nil
			end
			now.how, now.why, now.chat = "going", nil, answer.chat
			return live
		end)
		return nil
	end
	local code = if ok and type(answer) == "table" then answer.code else "error"
	if code == "before_restore" then
		local line = answer.continued_at or run.at
		Runs.put(id, run.once, function(row)
			row = row or { at = run.at, project = run.project }
			-- The one row stands for all that were due up to then.
			row.from = if run.from and run.from < run.at then run.from else nil
			return row
		end)
		over(id, run, "skipped", "restore")
		T.keep(id, function(live)
			live.seen = math.max(live.seen or 0, line)
			return live
		end)
		L.plan(id, task, clock)
		return "restore"
	elseif code == "day_limit" then
		over(id, run, "skipped", "day_limit")
		day_used(answer.retry_at, clock)
		return code
	elseif code == "project" then
		over(id, run, "skipped", "project")
		return code
	elseif code == "mode" or code == "agent" then
		over(id, run, "failed", code)
		L.failed(id, run.once)
		return code
	end
	-- No place, a restored backup nobody continued, or a start that broke: tried again each
	-- minute. Only the wait for Continue has no end.
	local why = if code == "open_limit" or code == "held" then code else "error"
	if why ~= "held" and (run.by_hand or clock.now - run.first >= TRIED_FOR) then
		if why == "open_limit" then
			over(id, run, "skipped", why)
		else
			over(id, run, "failed", why)
			L.failed(id, run.once)
		end
		return why
	end
	-- A start that broke may have made its session, so it stays the same occasion.
	local how = if why == "error" then "starting" else "waiting"
	T.keep(id, function(live)
		if not live.run or live.run.once ~= run.once then
			return nil
		end
		live.run.how, live.run.why = how, why
		return live
	end)
	Runs.put(id, run.once, function(row)
		if row then
			row.how, row.why = how, why
		end
		return row
	end)
	return why
end

-- Attends the occasion `at`: writes it, and asks for its session. When the one before has not
-- ended it is skipped, and said.
local function attend(id, task, at, label, clock)
	local once = `{id}:{at}`
	if (T.live(id).run or {}).how == "starting" then
		-- A stop came between writing it and its answer: it may have its session already.
		L.attempt(id, clock)
	end
	local live = T.live(id)
	local before = live.run
	local from = live.next
	if before and (before.how == "going" or before.how == "needs_you") then
		Runs.put(id, once, function(row)
			return row or { at = at, how = "skipped", why = "previous", project = task.project }
		end)
	elseif before and before.why == "held" then
		-- One line stands for all that wait for Continue.
		from = before.from or before.at
		Runs.drop(id, before.once)
	elseif before then
		over(id, before, "skipped", before.why)
	end
	local begun = false
	T.keep(id, function(now)
		begun = false
		if now.seen and now.seen >= at then
			return nil
		end
		now.seen, now.label = at, label
		if not now.run or (before and now.run.once == before.once and before.why == "held") then
			now.run = {
				once = once,
				at = at,
				from = from,
				how = "starting",
				first = clock.now,
				project = task.project,
				timed = task.timed,
			}
			begun = true
		end
		return now
	end)
	L.plan(id, task, clock)
	if begun then
		L.attempt(id, clock)
	end
end

-- Runs a task now, at the version that was read. Gives why it didn't, if so.
function L.run_now(id, version, clock)
	local task = T.get(id)
	if not task then
		return "gone"
	elseif task.v ~= version then
		return "changed"
	elseif not T.may_run(task) then
		return "waiting"
	elseif not T.projects()[task.project] then
		return "project"
	end
	local once = `{id}:now{Store.number("run")}`
	local began = T.keep(id, function(live)
		if live.run then
			return nil
		end
		live.run = {
			once = once,
			at = clock.now,
			how = "starting",
			first = clock.now,
			by_hand = version,
			project = task.project,
		}
		return live
	end)
	if not began then
		return "previous"
	end
	local why = L.attempt(id, clock)
	T.mark(id)
	return why
end

local function look_at(id, clock, projects, tag)
	local live = nutria.storage.get("live:" .. id)
	if not live then
		return
	end
	local run = live.run
	if run and run.how == "going" and not run.long and clock.now - (run.first or run.at) >= LONG then
		L.goes_on(id, run)
	end
	local trying = run and (run.how == "starting" or run.how == "waiting")
	local due = not (live.next and live.tag == tag and clock.now < live.next)
	if not due and not trying then
		return
	end
	local task = T.get(id)
	if not task then
		return
	end
	if not projects[task.project] then
		if not live.away then
			T.keep(id, function(now)
				now.away = true
				return now
			end)
		end
		return
	elseif live.away or (live.seen and live.seen > clock.now) then
		-- What passed while it was off there is not missed. And a clock that was ahead and was
		-- set back does not stop the task until it catches up.
		T.keep(id, function(now)
			now.away, now.seen = nil, clock.now
			return now
		end)
		L.plan(id, task, clock)
		due = false
	end
	if due and task.state == "on" and T.may_run(task) then
		local at, label = When.last(task.when, live.seen or task.made, clock.now, clock)
		if at and label ~= live.label and not Runs.find(id, `{id}:{at}`) then
			attend(id, task, at, label, clock)
			T.mark(id)
			return
		end
		if at then
			T.keep(id, function(now)
				now.seen = math.max(now.seen or 0, at)
				return now
			end)
		end
		L.plan(id, task, clock)
	end
	if trying then
		L.attempt(id, clock)
	end
	T.mark(id)
end

-- One look. A task that can't be looked at does not keep the others from their hour.
function L.look(clock)
	day_again(clock)
	local projects = T.projects()
	local tag = Clock.zone_tag(clock)
	for _, id in T.ids() do
		local ok, why = pcall(look_at, id, clock, projects, tag)
		if not ok then
			nutria.log(`looking at {id}: {why}`)
		end
	end
end

return L
