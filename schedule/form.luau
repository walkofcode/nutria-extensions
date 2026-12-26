-- The form, in two halves: what to ask and the kind of hours, then the hours and, for whoever
-- wants them, the agent and the rest. A form can't change its fields as it is filled in, and
-- what the project uses is known once there is a project. What was typed is kept as a draft
-- between the two, for a day.

local Store = require("./store")
local T = require("./tasks")
local Text = require("./lib/text")
local When = require("./when")
local Words = require("./words")
local pair = require("./lib/words").pair

local F = {}

local AS_PROJECT = pair("As the project", "Como el proyecto")

local MODES = { manual = pair("Manual", "Manual"), auto = pair("Auto", "Auto") }

local KINDS = {
	{ value = "days", title = pair("On days of the week", "En días de la semana") },
	{ value = "every", title = pair("Every so many hours", "Cada cierto número de horas") },
	{ value = "month", title = pair("One day of each month", "Un día de cada mes") },
	{ value = "once", title = pair("Once, on a date", "Una vez, en una fecha") },
}

local function call(handler, args)
	return { ["do"] = "ext.call", handler = handler, args = args }
end

local function field(name, title, input)
	return { t = "field", key = name, name = name, title = title, input = input }
end

-- What a task runs with, in a line. The names are the ids an agent is started with.
function F.with_words(task)
	local parts = {}
	for _, one in { task.agent, task.model, task.effort } do
		table.insert(parts, one)
	end
	if task.mode then
		table.insert(parts, MODES[task.mode])
	end
	if task.worktree then
		table.insert(parts, pair("a checkout of its own", "una copia de trabajo propia"))
	end
	return if #parts > 0 then Words.listed(parts, " · ") else AS_PROJECT
end

function F.draft(n)
	return n and nutria.storage.get(`draft:{n}`)
end

-- A form for a new task, or for `task` as it is now. `project` names the one the section is
-- open in.
function F.start(task, project)
	local n = Store.number("draft")
	local f = { kind = "days" }
	if task then
		local when = task.when
		f = {
			name = task.name,
			project = task.project,
			text = T.text(task),
			kind = when.kind,
			who = if task.agent or task.model then `{task.agent or ""}/{task.model or ""}` else "",
			effort = task.effort,
			mode = task.mode,
			worktree = task.worktree,
			late = task.late,
			[when.kind] = when,
		}
	else
		for id, name in T.projects() do
			if name == project then
				f.project = id
			end
		end
	end
	nutria.storage.set(`draft:{n}`, { at = os.time(), id = task and task.id, v = task and task.v, f = f })
	return { view = "form", draft = n, step = 1 }
end

function F.leave(n)
	local draft = F.draft(n)
	nutria.storage.delete(`draft:{n}`)
	return draft and draft.id
end

local function first_half(draft, n)
	local f = draft.f
	local projects = {}
	for id, name in T.projects() do
		table.insert(projects, { value = id, title = name })
	end
	table.sort(projects, function(a, b)
		return a.title < b.title
	end)
	return {
		t = "form",
		key = "first",
		title = if draft.id then pair("Edit the task", "Editar la tarea") else pair("New task", "Nueva tarea"),
		children = {
			field("name", pair("Name", "Nombre"), { kind = "text", value = f.name or "" }),
			field("project", pair("Project", "Proyecto"), { kind = "select", options = projects, value = f.project }),
			field("text", pair("What to ask", "Qué pedir"), { kind = "textarea", value = f.text or "" }),
			field("kind", pair("When it runs", "Cuándo se ejecuta"), { kind = "select", options = KINDS, value = f.kind }),
		},
		submit = call("form_next", { draft = n }),
		submit_title = pair("Next: the hours", "Siguiente: las horas"),
	}
end

local function hours_fields(f)
	local when = f[f.kind] or {}
	local hour = pair("Hour, as 08:00", "Hora, como 08:00")
	if f.kind == "days" then
		local days = {}
		for _, day in When.DAYS do
			table.insert(days, { value = day, title = Words.whole_days[day] })
		end
		return {
			field("days", pair("Days", "Días"), { kind = "multiselect", options = days, values = when.days or When.DAYS }),
			field("at", pair("Hours, as 08:00, 14:30", "Horas, como 08:00, 14:30"),
				{ kind = "text", value = table.concat(when.at or { "08:00" }, ", ") }),
		}
	elseif f.kind == "every" then
		return {
			field("hours", pair("Every how many hours", "Cada cuántas horas"), { kind = "number", value = when.hours or 4, min = 1, max = 168 }),
			field("first", pair("Counting from, as 08:00", "Contando desde, como 08:00"), { kind = "text", value = when.first or "08:00" }),
		}
	elseif f.kind == "month" then
		return {
			field("day", pair("Day of the month", "Día del mes"), { kind = "number", value = when.day or 1, min = 1, max = 31 }),
			field("at", hour, { kind = "text", value = when.at or "08:00" }),
		}
	end
	return {
		field("date", pair("Date", "Fecha"), { kind = "date", value = when.date }),
		field("at", hour, { kind = "text", value = when.at or "08:00" }),
	}
end

-- The selects for what is not the project's own, each saying what the project uses. What was
-- picked stays offered when Nutria no longer lists it.
local function option_fields(f)
	local choices = T.choices(f.project) or {}
	local defaults = choices.defaults or {}
	local who, efforts, seen = {}, {}, {}
	local uses
	for _, agent in choices.agents or {} do
		if agent.id == defaults.agent then
			uses = agent.name
			if defaults.model then
				local model, context = T.model(agent, defaults.model)
				uses ..= " · " .. (if model then model.name else defaults.model) .. (if context then " " .. context else "")
			end
		end
		table.insert(who, { value = agent.id .. "/", title = agent.name })
		for _, model in agent.models or {} do
			table.insert(who, { value = `{agent.id}/{model.id}`, title = `{agent.name} · {model.name}` })
			for _, effort in model.efforts or {} do
				if not seen[effort] then
					seen[effort] = true
					table.insert(efforts, { value = effort, title = effort })
				end
			end
		end
	end
	local function select(name, title, options, value, project_uses)
		local list = { { value = "", title = if project_uses then Words.join(AS_PROJECT, `: {project_uses}`) else AS_PROJECT } }
		local offered = value == nil or value == ""
		for _, option in options do
			table.insert(list, option)
			offered = offered or option.value == value
		end
		if not offered then
			table.insert(list, { value = value, title = value })
		end
		return field(name, title, { kind = "select", options = list, value = value or "" })
	end
	return {
		select("who", pair("Agent and model", "Agente y modelo"), who, f.who, uses),
		select("effort", pair("Effort", "Esfuerzo"), efforts, f.effort, defaults.effort),
		select("mode", pair("Permission mode", "Modo de permisos"),
			{ { value = "manual", title = MODES.manual }, { value = "auto", title = MODES.auto } }, f.mode, defaults.mode),
		field("late", pair("If the machine was off at its hour", "Si la máquina estaba apagada a su hora"), {
			kind = "select",
			options = {
				{ value = "", title = pair("Run it once when it is back", "Ejecutarla una vez al volver") },
				{ value = "skip", title = pair("Skip it past an hour", "Omitirla si pasa de una hora") },
			},
			value = f.late or "",
		}),
		field("worktree", pair("In a checkout of its own", "En una copia de trabajo propia"), { kind = "checkbox", value = f.worktree == true }),
	}
end

local function second_half(draft, n, clock)
	local f = draft.f
	local children = hours_fields(f)
	table.insert(children, {
		t = "item",
		key = "zone",
		tone = "muted",
		title = Words.join(pair("Hours of this machine: ", "Horas de esta máquina: "), clock.at(clock.now).zone),
	})
	table.insert(children, {
		t = "section",
		key = "more",
		title = pair("How it runs. Leave it as it is to use what the project uses.",
			"Cómo se ejecuta. Déjalo así para usar lo del proyecto."),
		children = option_fields(f),
	})
	return {
		t = "form",
		key = "second",
		title = f.name,
		children = children,
		submit = call("form_save", { draft = n, v = draft.v }),
		submit_title = pair("Save", "Guardar"),
	}
end

function F.draw(children, window, clock)
	local n = window.draft
	local draft = F.draft(n)
	table.insert(children, {
		t = "action",
		key = "back",
		icon = if window.step == 2 then "arrow_up" else "close",
		title = if window.step == 2 then pair("Back to what to ask", "Volver a qué pedir") else pair("Leave without saving", "Salir sin guardar"),
		action = call(if window.step == 2 then "form_back" else "form_leave", { draft = n }),
	})
	table.insert(children, if window.step == 2 then second_half(draft, n, clock) else first_half(draft, n))
end

local function wrong(text)
	return { text = text, tone = "danger" }
end

function F.next(n, values)
	local draft = F.draft(n)
	if not draft then
		return nil, wrong(pair("That form is no longer kept. Start again.", "Ese formulario ya no se guarda. Empieza de nuevo."))
	end
	local f = draft.f
	f.name = Text.trimmed(values.name)
	f.text = values.text
	f.project = values.project
	f.kind = values.kind or "days"
	nutria.storage.set(`draft:{n}`, draft)
	local why
	if f.name == "" then
		why = pair("Give it a name.", "Ponle un nombre.")
	elseif not f.project then
		why = pair("Choose its project.", "Elige su proyecto.")
	elseif Text.trimmed(f.text) == "" then
		why = pair("Write what to ask.", "Escribe qué quieres pedir.")
	end
	return { view = "form", draft = n, step = if why then 1 else 2 }, why and wrong(why)
end

local function hours_of(kind, values)
	if kind == "days" then
		local at = {}
		for one in string.gmatch(values.at or "", "[^,;%s]+") do
			table.insert(at, one)
		end
		return { kind = kind, days = values.days, at = at }
	end
	return { kind = kind, hours = values.hours, first = values.first, day = values.day, date = values.date, at = values.at }
end

-- Saves the form against the version `v` it was opened with. Gives the task; or nothing, why
-- and the half to show again; or nothing, the task's id and "changed".
function F.save(n, v, values, clock)
	local draft = F.draft(n)
	if not draft then
		return nil, wrong(pair("That form is no longer kept. Start again.", "Ese formulario ya no se guarda. Empieza de nuevo.")), 1
	end
	local f = draft.f
	local agent, model = string.match(values.who or "", "^([^/]*)/?(.*)$")
	f.who, f.effort, f.mode, f.late, f.worktree = values.who, values.effort, values.mode, values.late, values.worktree
	f[f.kind] = hours_of(f.kind, values)
	local given = {
		name = f.name,
		project = f.project,
		text = f.text,
		when = f[f.kind],
		agent = agent,
		model = model,
		effort = f.effort or "",
		mode = f.mode or "",
		late = f.late or "",
		worktree = f.worktree == true,
	}
	local task, why, state
	if draft.id then
		task, why, state = T.edit(draft.id, given, false, v, clock)
	else
		task, why = T.add(given, false, clock)
	end
	if task or state then
		nutria.storage.delete(`draft:{n}`)
		return task, draft.id, state and "changed"
	end
	nutria.storage.set(`draft:{n}`, draft)
	return nil, wrong(why), 2
end

return F
