-- What a task is, who may change it, and which version of it runs.
--
-- `v` goes up with every change, and `on` is the version a person turned on: a run starts only
-- when they are the same. `state` says what is shown and whether its hours count:
--   on        its hours start a run
--   waiting   an agent wrote or asked for it: a person has to read it and turn it on
--   paused    someone paused it
--   failed    three failures in a row turned it off
--   done      it ran once, and that was all

local Store = require("./store")
local Text = require("./lib/text")
local When = require("./when")
local json = require("./lib/json")
local pair = require("./lib/words").pair

local T = {}

T.MOST = 200
local TEXT_BYTES = 16 * 1024
local ALL_BYTES = 4 * 1024 * 1024
local NAME_CHARS = 80

-- `timed` is the version its hours are from: what waits to start from other hours is left out.

-- What of a task is written by whoever makes it, besides its text and when.
local OPTIONS = { "agent", "model", "effort", "mode", "worktree", "late" }

function T.get(id)
	return nutria.storage.get("task:" .. id)
end

function T.ids()
	return Store.ids("task")
end

function T.text(task)
	return nutria.storage.get(task.text)
end

function T.live(id)
	return nutria.storage.get("live:" .. id) or {}
end

-- Changes what is under way of a task that is still there.
function T.keep(id, change)
	return Store.update("live:" .. id, function(live)
		return if live then change(live) else nil
	end)
end

-- The projects the extension is on in: their names by id. An id outlives a rename, and a new
-- project under an old name has another.
function T.projects()
	local names = {}
	for _, one in nutria.projects() do
		if one.enabled then
			names[one.id] = one.project
		end
	end
	return names
end

function T.may_run(task)
	return task.on == task.v
end

local function blank(value)
	return value == nil or value == ""
end

local function named(list, id)
	for _, one in list or {} do
		if one.id == id then
			return one
		end
	end
	return nil
end

-- The model of `agent` that `id` names, and what `id` adds to it. Claude's may say how much
-- context it has, as in `big[1m]`, and is listed without it. Nutria takes a model's full name
-- too, which it doesn't tell: that one is not found here.
function T.model(agent, id)
	local model, context = named(agent.models, id), nil
	if not model and id and agent.id == "claude" then
		local listed
		listed, context = string.match(id, "^([^%[%]]+)(%[[^%[%]]+%])$")
		model = named(agent.models, listed)
	end
	return model, if model then context else nil
end

-- What the project can start a session with; nothing when Nutria can't say.
function T.choices(project)
	local ok, choices = pcall(nutria.chats.choices, project)
	return if ok and type(choices) == "table" then choices else nil
end

local function check_options(f, project)
	if f.mode and f.mode ~= "manual" and f.mode ~= "auto" then
		return pair("The mode is manual or auto.", "El modo es manual o auto.")
	end
	if f.late and f.late ~= "skip" then
		return pair("When it is late it runs once, or skip leaves it out.", "Si llega tarde se ejecuta una vez, o skip la omite.")
	end
	if not (f.agent or f.model or f.effort) then
		return nil
	end
	local choices = T.choices(project)
	if not choices then
		return nil
	end
	local defaults = choices.defaults or {}
	local agent = named(choices.agents, f.agent or defaults.agent)
	if not agent then
		return pair("That agent is not on this machine.", "Ese agente no está en esta máquina.")
	end
	-- The project's model is of the project's agent: another one starts with its own.
	local model_id = f.model or (if agent.id == defaults.agent then defaults.model else nil)
	local model = T.model(agent, model_id)
	if f.model and not model then
		return pair("That agent has no such model.", "Ese agente no tiene ese modelo.")
	end
	if f.effort and model and not table.find(model.efforts or {}, f.effort) then
		return pair("That model has no such effort.", "Ese modelo no tiene ese esfuerzo.")
	end
	return nil
end

-- The fields `given`, over those of `was`, as they are kept, or nothing and why. An empty
-- option is the project's own.
local function checked(given, was, was_text, clock, projects)
	local f = { project = given.project or was.project }
	if not projects[f.project] then
		return nil, pair("Schedule is not on in that project.", "Schedule no está activada en ese proyecto.")
	end
	local name = if given.name == nil then was.name or "" else given.name
	f.name = Text.trimmed(string.gsub(name, "%c+", " "))
	if f.name == "" or utf8.len(f.name) > NAME_CHARS then
		return nil, pair(`The name has 1 to {NAME_CHARS} characters.`, `El nombre tiene de 1 a {NAME_CHARS} caracteres.`)
	end
	local text = if given.text == nil then was_text or "" else given.text
	if Text.trimmed(text) == "" then
		return nil, pair("Write what to ask.", "Escribe qué quieres pedir.")
	elseif #text > TEXT_BYTES then
		return nil, pair("The text is over 16 KiB.", "El texto pasa de 16 KiB.")
	end
	for _, option in OPTIONS do
		local value = given[option]
		if value == nil then
			value = was[option]
		end
		local default = blank(value) or value == false or (option == "late" and value == "run")
		f[option] = if default then nil else value
	end
	local why = check_options(f, f.project)
	if why then
		return nil, why
	end
	local kept = was.when
	if kept and (given.when == nil or (kept.kind == "once" and type(given.when) == "table"
		and given.when.kind == "once" and given.when.date == kept.date and given.when.at == kept.at)) then
		-- The date of a task that ran is past, and its text may still be changed.
		f.when = kept
	else
		local when, wrong = When.checked(given.when, clock.now, clock)
		if not when then
			return nil, wrong
		end
		f.when = if was.when and When.same(when, was.when) then was.when else when
	end
	return f, nil, text
end

-- Counts a task's bytes against what all may take; says why it can't have them.
local function reserve(id, f, text)
	local bytes = Store.size(text) + #json.encode(f) + 200
	local _, why = Store.update("sizes", function(sizes)
		sizes = sizes or {}
		sizes.tasks = sizes.tasks or {}
		local count, total = 0, bytes
		for other, size in sizes.tasks do
			if other ~= id then
				count += 1
				total += size
			end
		end
		if count >= T.MOST then
			return nil, pair(`There are {T.MOST} tasks, the most there can be. Remove one first.`,
				`Hay {T.MOST} tareas, el máximo. Quita una antes.`)
		elseif total > ALL_BYTES and bytes > (sizes.tasks[id] or 0) then
			return nil, pair("The tasks take 4 MiB, the most they can. Shorten or remove one first.",
				"Las tareas ocupan 4 MiB, el máximo. Acorta o quita una antes.")
		end
		sizes.tasks[id] = bytes
		return sizes
	end)
	return why
end

-- Says in `marks` whether a task waits for the user.
function T.mark(id)
	local task = T.get(id)
	local run = T.live(id).run
	local waits = task ~= nil
		and (task.state == "waiting" or task.state == "failed" or (run ~= nil and run.how == "needs_you"))
	Store.update("marks", function(marks)
		marks = marks or {}
		if (marks[id] == true) == waits then
			return nil
		end
		marks[id] = if waits then true else nil
		return marks
	end)
end

local function settle_item(id)
	local item
	T.keep(id, function(live)
		item = live.item
		if not item then
			return nil
		end
		live.item = nil
		return live
	end)
	if item then
		-- The user may have settled it already.
		pcall(nutria.needs_you.done, item)
	end
end
T.settle_item = settle_item

-- Puts a line in Needs you, in place of the task's last one. It names the task and holds
-- nothing of its text.
function T.tell(id, text)
	settle_item(id)
	local item = nutria.needs_you.add(text)
	T.keep(id, function(live)
		live.item = item
		return live
	end)
end

-- A new task, or nothing and why. One made by an agent waits.
function T.add(given, by_agent, clock)
	local f, why, text = checked(given, {}, nil, clock, T.projects())
	if not f then
		return nil, why
	end
	local id = "t" .. Store.number("task")
	why = reserve(id, f, text)
	if why then
		return nil, why
	end
	f.id = id
	f.v, f.timed = 1, 1
	f.made = clock.now
	f.agent_made = by_agent or nil
	f.state = if by_agent then "waiting" else "on"
	f.on = if by_agent then nil else 1
	f.text = `text:{id}:{Store.number("text")}`
	nutria.storage.set(f.text, text)
	-- Before the task: one that is on always says since when its hours count.
	nutria.storage.set("live:" .. id, { seen = clock.now })
	nutria.storage.set("task:" .. id, f)
	T.mark(id)
	return f
end

-- Changes a task. `version` is the one whoever changes it had read, when they say it. Gives
-- the task as it is now, or nothing and why; `changed` as the third when it has another
-- version. A person's change keeps it on, paused or waiting, as it was. An agent's waits.
function T.edit(id, given, by_agent, version, clock)
	local was = T.get(id)
	if not was then
		return nil, nil, "gone"
	elseif version and was.v ~= version then
		return nil, nil, "changed"
	end
	local was_text = T.text(was)
	if not was_text then
		-- Another change took it between the two reads.
		return nil, nil, "changed"
	end
	local f, why, text = checked(given, was, was_text, clock, T.projects())
	if not f then
		return nil, why
	end
	local other_time = not When.same(f.when, was.when)
	local same = text == was_text and not other_time and f.name == was.name and f.project == was.project
	for _, option in OPTIONS do
		same = same and f[option] == was[option]
	end
	if same then
		return was
	end
	why = reserve(id, f, text)
	if why then
		return nil, why
	end
	f.id, f.made, f.agent_made = id, was.made, was.agent_made
	f.v = was.v + 1
	f.timed = if other_time then f.v else was.timed
	if by_agent then
		f.state = "waiting"
		f.on = was.on
	else
		-- A new hour gives a task that had run its once another one.
		f.state = if was.state == "done" and other_time then "on" else was.state
		f.on = if T.may_run(was) then f.v else was.on
	end
	f.text = was.text
	if text ~= was_text then
		f.text = `text:{id}:{Store.number("text")}`
		nutria.storage.set(f.text, text)
	end
	if other_time then
		T.keep(id, function(live)
			live.seen, live.label, live.next = clock.now, nil, nil
			return live
		end)
	end
	if not nutria.storage.replace("task:" .. id, was, f) then
		if f.text ~= was.text then
			nutria.storage.delete(f.text)
		end
		return nil, nil, "changed"
	end
	if f.text ~= was.text then
		nutria.storage.delete(was.text)
	end
	settle_item(id)
	T.mark(id)
	return f
end

-- Turns on the version `version`, which is what a person read. Nothing is done when the task
-- has another. The comparison and the write are one step: `was` is what was compared.
function T.turn_on(id, version, clock)
	local was = T.get(id)
	if not was then
		return nil, "gone"
	elseif was.v ~= version then
		return nil, "changed"
	elseif was.state == "on" and T.may_run(was) then
		return was
	end
	-- What passed while it was off is not missed. Written first: were this to stop here, a
	-- task still off is all there is.
	T.keep(id, function(live)
		live.seen, live.next, live.fails = clock.now, nil, nil
		return live
	end)
	local now = Store.copy(was)
	now.state = "on"
	now.on = version
	if not nutria.storage.replace("task:" .. id, was, now) then
		return nil, "changed"
	end
	settle_item(id)
	T.mark(id)
	return now
end

-- Moves a task from one of `from` to `state`, whatever else changed meanwhile.
function T.set_state(id, state, from)
	local task = Store.update("task:" .. id, function(task)
		if not task or task.state == state or (from and not table.find(from, task.state)) then
			return nil
		end
		task.state = state
		return task
	end)
	if task then
		T.mark(id)
	end
	return task
end

-- Removes a task, its history and what was under way. Its session, if one is going, goes on.
function T.remove(id)
	local task = T.get(id)
	if not task then
		return false
	end
	settle_item(id)
	nutria.storage.delete("task:" .. id)
	T.sweep(id)
	return true
end

-- Deletes what is left of a task that is no more.
function T.sweep(id)
	for _, key in nutria.storage.keys() do
		local _, of = string.match(key, "^(%l+):(t%d+)")
		if of == id then
			nutria.storage.delete(key)
		end
	end
	for _, key in { "sizes", "marks" } do
		Store.update(key, function(kept)
			if not kept then
				return nil
			end
			if key == "marks" then
				kept[id] = nil
			else
				for _, part in { "tasks", "history" } do
					if kept[part] then
						kept[part][id] = nil
					end
				end
			end
			return kept
		end)
	end
end

-- At each start: what a stop left half done. A text no task names, and forms never saved.
function T.tidy(now)
	local tasks, texts = {}, {}
	for _, id in T.ids() do
		local task = T.get(id)
		tasks[id] = true
		if task then
			texts[task.text] = true
		end
	end
	local gone = {}
	for _, key in nutria.storage.keys() do
		local kind, id = string.match(key, "^(%l+):(t%d+)")
		if id and not tasks[id] then
			gone[id] = true
		elseif kind == "text" and not texts[key] then
			nutria.storage.delete(key)
		elseif string.sub(key, 1, 6) == "draft:" then
			local draft = nutria.storage.get(key)
			if draft and now - (draft.at or 0) > 86400 then
				nutria.storage.delete(key)
			end
		end
	end
	for id in (nutria.storage.get("sizes") or {}).tasks or {} do
		if not tasks[id] then
			gone[id] = true
		end
	end
	for id in gone do
		T.sweep(id)
	end
end

return T
