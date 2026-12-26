-- The tools, for the user at a terminal and for agents. A call that names the session it comes
-- from is an agent's: it sees and touches only the tasks of its project, what it adds or
-- changes waits for the user, and it can't run one. Any other task is one that does not exist.

local Clock = require("./clock")
local L = require("./look")
local Runs = require("./runs")
local T = require("./tasks")
local Words = require("./words")

local H = {}

local function refuse(why)
	error(if type(why) == "table" then why.en else why, 0)
end

-- The project an agent's call is held to; nothing for the user's.
local function agents_project(input)
	local chat = input.chat
	if not chat then
		return nil
	elseif chat.machine then
		refuse("Each machine keeps its own scheduled tasks: call this from a session on it.")
	elseif not chat.project_id then
		refuse("Nutria did not say which project this session is in.")
	end
	return chat.project_id
end

local function named(input)
	local held = agents_project(input)
	local id = input.args.id
	local task = if string.match(id, "^t%d+$") then T.get(id) else nil
	if not task or (held and task.project ~= held) then
		refuse(`There is no scheduled task {id} here.`)
	end
	return task, held ~= nil
end

-- The id of the project `name` names, by its id or its name now.
local function project_named(name)
	for id, project in T.projects() do
		if name == id or name == project then
			return id
		end
	end
	return nil
end

local function when_given(when)
	return {
		kind = when.kind,
		days = when.days,
		at = when.at,
		hours = when.hours,
		first = when.first,
		day = when.day,
		date = when.date,
	}
end

local function described(task, clock, projects, held)
	local live = T.live(task.id)
	local last = Runs.seen(task.id, held)[1]
	return {
		id = task.id,
		name = task.name,
		version = task.v,
		state = task.state,
		project = projects[task.project] or "(Schedule is off there)",
		when = when_given(task.when),
		runs = Words.when(clock, task.when).en,
		next = if task.state == "on" then Words.stamp(clock, live.next) else nil,
		last = if last then { at = Words.stamp(clock, last.at), went = Words.run(last).en } else nil,
	}
end

-- A task whole, as `show` gives it and as whoever turns it on has to read it.
local function whole(task, clock, runs, held)
	local out = described(task, clock, T.projects(), held)
	out.zone = clock.at(clock.now).zone
	out.text = T.text(task)
	out.agent, out.model, out.effort = task.agent, task.model, task.effort
	out.mode, out.worktree = task.mode, task.worktree
	out.late = task.late or "run"
	out.history = {}
	for i, row in Runs.seen(task.id, held) do
		if i > runs then
			break
		end
		table.insert(out.history, {
			at = Words.stamp(clock, row.at),
			went = Words.run(row).en,
			reason = row.note,
			late = row.late and Words.late(row).en,
			session = row.chat,
			summary = Runs.said(task.id, row.once),
			summary_deleted = row.cut,
		})
	end
	return out
end

function H.tool_list(input)
	local held = agents_project(input)
	local project = input.args.project
	local wanted = held
	if project then
		wanted = project_named(project)
		if not wanted or (held and wanted ~= held) then
			refuse(`Schedule is not on in a project {project} here.`)
		end
	end
	local clock, projects = Clock.read(), T.projects()
	local tasks = {}
	for _, id in T.ids() do
		local task = T.get(id)
		if task and (not wanted or task.project == wanted) then
			table.insert(tasks, described(task, clock, projects, held))
		end
	end
	return { zone = clock.at(clock.now).zone, tasks = tasks }
end

function H.tool_show(input)
	local task, by_agent = named(input)
	local runs = math.clamp(math.floor(input.args.runs or 5), 0, Runs.KEPT)
	return whole(task, Clock.read(), runs, by_agent and task.project or nil)
end

local function fields(args, project)
	return {
		name = args.name,
		text = args.text,
		when = args.when,
		project = project,
		agent = args.agent,
		model = args.model,
		effort = args.effort,
		mode = args.mode,
		worktree = args.worktree,
		late = args.late,
	}
end

local WAITS = "It does not run until the user turns it on, in Scheduled, after reading it."

local function answer(task, clock, by_agent)
	L.plan(task.id, task, clock)
	local out = described(T.get(task.id) or task, clock, T.projects(), by_agent and task.project or nil)
	if task.state == "waiting" then
		out.note = if by_agent then WAITS else "It waits to be turned on."
	end
	return out
end

function H.tool_add(input)
	local held, args = agents_project(input), input.args
	local project = held
	if args.project then
		project = project_named(args.project)
		if held and project ~= held then
			refuse("An agent adds tasks only to the project of its session.")
		elseif not project then
			refuse(`Schedule is not on in a project {args.project} here.`)
		end
	elseif not held then
		refuse("Say the project the task is for.")
	end
	local clock = Clock.read()
	local task, why = T.add(fields(args, project), held ~= nil, clock)
	if not task then
		refuse(why)
	end
	return answer(task, clock, held ~= nil)
end

-- Why nothing was done, with what there is to read now.
local function read_first(task, clock, said)
	local text = T.text(task) or ""
	refuse(`{said}\n\n{task.name} · version {task.v} · {Words.when(clock, task.when).en}\n\n{text}`)
end

function H.tool_edit(input)
	local task, by_agent = named(input)
	local args = input.args
	local project
	if args.project then
		project = project_named(args.project)
		if by_agent and project ~= task.project then
			refuse("An agent can't move a task to another project.")
		elseif not project then
			refuse(`Schedule is not on in a project {args.project} here.`)
		end
	end
	local clock = Clock.read()
	local now, why, state = T.edit(task.id, fields(args, project), by_agent, args.version, clock)
	if state == "changed" then
		read_first(T.get(task.id) or task, clock, "Nothing was changed: the task has another version now.")
	elseif not now then
		refuse(why or `There is no scheduled task {task.id} here.`)
	end
	return answer(now, clock, by_agent)
end

function H.tool_pause(input)
	local task, by_agent = named(input)
	T.set_state(task.id, "paused")
	return described(T.get(task.id) or task, Clock.read(), T.projects(), by_agent and task.project or nil)
end

local function check_version(task, version, clock, what)
	if version ~= task.v then
		read_first(task, clock, if version
			then `Nothing was done: the task has another version now. Read it, and {what} with this version.`
			else `Read the task first, and {what} with its version.`)
	end
end

function H.tool_resume(input)
	local task, by_agent = named(input)
	local clock = Clock.read()
	if by_agent then
		if task.state == "on" then
			return described(task, clock, T.projects(), task.project)
		end
		T.set_state(task.id, "waiting")
		return answer(T.get(task.id) or task, clock, true)
	end
	check_version(task, input.args.version, clock, "resume it")
	local now = T.turn_on(task.id, input.args.version, clock)
	if not now then
		read_first(T.get(task.id) or task, clock, "Nothing was turned on: the task changed. Read it again.")
	end
	return answer(now, clock, false)
end

function H.tool_run(input)
	local task, by_agent = named(input)
	if by_agent then
		refuse("Only the user can run a scheduled task now.")
	end
	local clock = Clock.read()
	check_version(task, input.args.version, clock, "run it")
	local why = L.run_now(task.id, input.args.version, clock)
	if why == "changed" then
		read_first(T.get(task.id) or task, clock, "It was not run: the task changed. Read it again.")
	elseif why == "waiting" then
		refuse("Turn it on first: this version was not turned on.")
	elseif why == "previous" then
		refuse("It was not run: the previous run has not ended.")
	elseif why then
		refuse(`It was not run: {(Words.why[why] or Words.why.error).en}.`)
	end
	local last = Runs.rows(task.id)[1]
	return { id = task.id, session = last and last.chat }
end

function H.tool_remove(input)
	local task = named(input)
	T.remove(task.id)
	return { removed = task.id, name = task.name }
end

return H
