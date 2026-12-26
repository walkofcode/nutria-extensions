-- The section: the list, a task and a run. It is drawn only for a window that opened it, which
-- keeps where it is (`window`). A button carries the version of the task that was drawn, and
-- Nutria gives a handler what the drawing held, so what is pressed is what was read.

local Clock = require("./clock")
local Door = require("./door")
local Form = require("./form")
local L = require("./look")
local Pages = require("./lib/pages")
local Runs = require("./runs")
local T = require("./tasks")
local Text = require("./lib/text")
local Words = require("./words")
local pair = require("./lib/words").pair

local P = {}

local function call(handler, args)
	return { ["do"] = "ext.call", handler = handler, args = args }
end

local function button(key, title, icon, action, tone)
	return { t = "action", key = key, title = title, icon = icon, tone = tone, action = action }
end

local function fact(key, name, value)
	return { t = "fact", key = key, name = name, value = value }
end

local function back(key, title, args)
	return button(key, title, "arrow_up", call("browse", args))
end

local function message(children, said)
	if said then
		table.insert(children, { t = "item", key = "said", title = said.text, tone = said.tone, emphasis = true })
	end
end

-- A long text in as many plain rows as it takes. Plain, so that nothing written in it is
-- hidden by how it is drawn: it is what a person turns on.
local function plain(children, key, text)
	local n = 0
	while text ~= "" do
		n += 1
		local part = Text.first_bytes(text, 7500)
		table.insert(children, { t = "item", key = `{key}{n}`, title = part })
		text = string.sub(text, #part + 1)
	end
end

local ICONS = { waiting = "bell", paused = "stop", failed = "warning", done = "check", on = "clock" }

local function waits(task, live)
	return task.state == "waiting" or (live.run and live.run.how == "needs_you")
end

-- When a task runs next, or why it won't.
local function next_words(task, live, clock)
	if task.state ~= "on" then
		return Words.state[task.state]
	end
	return if live.next then Words.moment(clock, live.next) else pair("Nothing left to run", "No queda nada por ejecutar")
end

local function row(entry, clock, projects)
	local task, live = entry.task, entry.live
	local last = Runs.rows(task.id)[1]
	local line = { projects[task.project] or pair("Off in its project", "Desactivada en su proyecto"), next_words(task, live, clock) }
	if last then
		table.insert(line, Words.join(pair("Last: ", "Última: "), Words.how[last.how] or Words.how.failed))
	end
	-- A row has one icon: a last run that failed shows over a clock, never over what waits.
	local failed = task.state == "on" and last ~= nil and last.how == "failed"
	return button(task.id, Words.join(task.name, "\n", Words.listed(line, " · ")), if failed then "warning" else ICONS[task.state],
		call("browse", { view = "task", id = task.id }), if failed or waits(task, live) then "warning" else nil)
end

-- The tasks as the list has them: those that wait for the user, those with a next run by its
-- hour, and the rest by name.
local function ordered()
	local list = {}
	for _, id in T.ids() do
		local task = T.get(id)
		if task then
			table.insert(list, { task = task, live = T.live(id) })
		end
	end
	local function place(entry)
		if waits(entry.task, entry.live) then
			return 1
		end
		return if entry.task.state == "on" and entry.live.next then 2 else 3
	end
	for _, entry in list do
		entry.place = place(entry)
	end
	table.sort(list, function(a, b)
		if a.place ~= b.place then
			return a.place < b.place
		elseif a.place == 2 and a.live.next ~= b.live.next then
			return a.live.next < b.live.next
		elseif a.task.name ~= b.task.name then
			return a.task.name < b.task.name
		end
		return a.task.id < b.task.id
	end)
	return list
end

local function task_rows(after, clock)
	local projects = T.projects()
	return Pages.rows(ordered(), after, Pages.budget(), function(entry)
		return row(entry, clock, projects)
	end, function(n)
		return call("more", { after = n })
	end)
end

local function draw_list(children, clock)
	table.insert(children, button("new", pair("New task", "Nueva tarea"), "plus", call("new_task"), "accent"))
	local rows = task_rows(0, clock)
	if #rows == 0 then
		table.insert(children, {
			t = "empty",
			key = "none",
			icon = "clock",
			text = pair("No tasks yet. Write what you want done and at which hours, and a session starts by itself.",
				"Aún no hay tareas. Escribe qué quieres que se haga y a qué horas, y una sesión empieza sola."),
		})
	end
	for _, one in rows do
		table.insert(children, one)
	end
	table.insert(children, {
		t = "item",
		key = "zone",
		tone = "muted",
		title = Words.join(pair("Hours of this machine: ", "Horas de esta máquina: "), clock.at(clock.now).zone),
	})
	table.insert(children, button("refresh", pair("Refresh", "Actualizar"), "clock", call("browse", { view = "list" })))
end

local function buttons(task, live)
	local mine = { id = task.id, v = task.v }
	local out = {}
	if task.state ~= "on" or not T.may_run(task) then
		table.insert(out, button("turn_on",
			if task.state == "waiting" or not T.may_run(task) then pair("Turn on", "Activar") else pair("Resume", "Reanudar"),
			"check", call("turn_on", mine), "accent"))
	end
	if T.may_run(task) then
		table.insert(out, button("run_now", pair("Run now", "Ejecutar ahora"), "arrow_up", call("run_now", mine)))
	end
	if task.state == "on" then
		table.insert(out, button("pause", pair("Pause", "Pausar"), "stop", call("pause", mine)))
	end
	table.insert(out, button("edit", pair("Edit", "Editar"), "compose", call("edit", mine)))
	table.insert(out, button("remove", pair("Remove", "Quitar"), "close", {
		["do"] = "confirm",
		prompt = pair(`Remove “{task.name}” and its history? A session it started stays open.`,
			`¿Quitar “{task.name}” y su historial? Una sesión que haya empezado sigue abierta.`),
		action = call("remove", mine),
	}, "danger"))
	return { t = "section", key = "actions", row = true, children = out }
end

local function run_row(id, clock)
	return function(one)
		local line = { Words.run(one) }
		local late = Words.late(one)
		if late then
			table.insert(line, late)
		end
		return button("run-" .. string.gsub(one.once, ":", "-"),
			Words.join(Words.moment(clock, one.at), " · ", Words.listed(line, " · ")),
			if one.how == "failed" then "warning" elseif one.how == "needs_you" then "bell" elseif one.how == "finished" then "check" else "clock",
			call("browse", { view = "run", id = id, once = one.once }))
	end
end

local function draw_task(children, task, clock)
	local live, projects = T.live(task.id), T.projects()
	table.insert(children, { t = "item", key = "name", title = task.name, emphasis = true,
		note = Words.state[task.state], tone = if waits(task, live) then "warning" else nil })
	for _, one in {
		fact("when", pair("When", "Cuándo"), Words.when(clock, task.when)),
		fact("next", pair("Next", "Próxima"), next_words(task, live, clock)),
		fact("project", pair("Project", "Proyecto"), projects[task.project] or pair("Off in its project", "Desactivada en su proyecto")),
		fact("with", pair("With", "Con"), Form.with_words(task)),
		fact("late", pair("If late", "Si llega tarde"), if task.late == "skip"
			then pair("Skipped past an hour", "Se omite si pasa de una hora")
			else pair("Runs once", "Se ejecuta una vez")),
	} do
		table.insert(children, one)
	end
	local asks = {}
	plain(asks, "text", T.text(task) or "")
	table.insert(children, { t = "section", key = "asks", title = pair("What it asks", "Qué pide"), children = asks })
	table.insert(children, buttons(task, live))
	local rows = Runs.rows(task.id)
	local listed = Pages.rows(rows, 0, Pages.budget(), run_row(task.id, clock), function()
		return call("browse", { view = "task", id = task.id })
	end)
	if #listed == 0 then
		table.insert(listed, { t = "empty", key = "none", text = pair("It has not run yet", "Aún no se ha ejecutado") })
	end
	table.insert(children, { t = "section", key = "runs", title = pair("Runs", "Ejecuciones"), children = listed })
end

local function draw_run(children, task, one, clock)
	table.insert(children, { t = "item", key = "name", title = task.name, emphasis = true, note = Words.moment(clock, one.at) })
	table.insert(children, fact("how", pair("How it went", "Cómo fue"), Words.run(one)))
	if one.from then
		table.insert(children, fact("from", pair("Since", "Desde"), Words.moment(clock, one.from)))
	end
	if one.late then
		table.insert(children, fact("late", pair("Late", "Retraso"), Words.late(one)))
	end
	if one.ended then
		table.insert(children, fact("ended", pair("Ended", "Terminó"), Words.moment(clock, one.ended)))
	end
	if one.note then
		table.insert(children, fact("note", pair("Reason", "Motivo"), one.note))
	end
	local said = Runs.said(task.id, one.once)
	if said then
		table.insert(children, { t = "section", key = "said", title = pair("Its summary", "Su resumen"),
			children = { { t = "markdown", key = "text", text = said } } })
	elseif one.cut then
		table.insert(children, { t = "item", key = "cut", title = pair("Its summary was deleted to make room", "Su resumen se borró para hacer sitio") })
	elseif one.gone then
		table.insert(children, { t = "item", key = "gone", title = pair("Its session was removed", "Su sesión se eliminó") })
	end
	if one.chat then
		table.insert(children, button("session", pair("Open the session", "Abrir la sesión"), "compose", { ["do"] = "chat.open", chat = one.chat }))
	end
end

-- The section as `window` has it, with `said` above it. Nothing here is ever published.
local function draw(window, scope, said)
	local clock = Clock.read()
	local children = {}
	local task = window.id and T.get(window.id)
	local one = task and window.view == "run" and Runs.find(task.id, window.once)
	local to_list = pair("All tasks", "Todas las tareas")
	if window.view == "form" and Form.draft(window.draft) then
		message(children, said)
		Form.draw(children, window, clock)
	elseif one then
		table.insert(children, back("back", pair("Back to the task", "Volver a la tarea"), { view = "task", id = task.id }))
		message(children, said)
		draw_run(children, task, one, clock)
	elseif task then
		table.insert(children, back("back", to_list, { view = "list" }))
		message(children, said)
		draw_task(children, task, clock)
	else
		message(children, said)
		draw_list(children, clock)
	end
	return { t = "list", title = pair("Scheduled", "Programadas"), children = children }
end

local function at(input, window, said)
	window.open = true
	return { window = window, tree = draw(window, input.scope, said) }
end

function P.render(input)
	local window = input.window
	if type(window) ~= "table" or not window.open then
		return Door.tree()
	end
	return draw(window, input.scope)
end

function P.browse(input)
	local a = input.args or {}
	return at(input, { view = a.view, id = a.id, once = a.once })
end

function P.more(input)
	return { tree = { t = "list", children = task_rows(input.args.after, Clock.read()) } }
end

local GONE = { text = pair("That task is no longer here.", "Esa tarea ya no está."), tone = "warning" }

local CHANGED = {
	text = pair("Nothing was done: the task changed. This is how it is now. Read it again.",
		"No se hizo nada: la tarea cambió. Así está ahora. Vuelve a leerla."),
	tone = "warning",
}

local function to_task(input, said)
	return at(input, { view = "task", id = input.args.id }, said)
end

function P.turn_on(input)
	local clock = Clock.read()
	local task, why = T.turn_on(input.args.id, input.args.v, clock)
	if not task then
		return to_task(input, if why == "gone" then GONE else CHANGED)
	end
	L.plan(task.id, task, clock)
	return to_task(input)
end

function P.pause(input)
	T.set_state(input.args.id, "paused")
	return to_task(input)
end

function P.run_now(input)
	local why = L.run_now(input.args.id, input.args.v, Clock.read())
	if why == "gone" then
		return to_task(input, GONE)
	elseif why == "changed" then
		return to_task(input, CHANGED)
	elseif why == "waiting" then
		return to_task(input, { text = pair("Turn it on first.", "Actívala antes."), tone = "warning" })
	elseif why then
		return to_task(input, {
			text = Words.join(pair("It was not run: ", "No se ejecutó: "), Words.why[why] or Words.why.error, "."),
			tone = "warning",
		})
	end
	return to_task(input)
end

function P.remove(input)
	T.remove(input.args.id)
	return at(input, { view = "list" })
end

function P.new_task(input)
	return at(input, Form.start(nil, input.scope and input.scope.project))
end

function P.edit(input)
	local task = T.get(input.args.id)
	if not task then
		return to_task(input, GONE)
	elseif task.v ~= input.args.v then
		return to_task(input, CHANGED)
	end
	return at(input, Form.start(task))
end

-- The first half of the form: what to ask, and the kind of hours the second half asks for.
function P.form_next(input)
	local window, said = Form.next(input.args.draft, input.values or {})
	return at(input, window or { view = "list" }, said)
end

function P.form_back(input)
	return at(input, { view = "form", draft = input.args.draft, step = 1 })
end

function P.form_leave(input)
	local id = Form.leave(input.args.draft)
	return at(input, if id then { view = "task", id = id } else { view = "list" })
end

function P.form_save(input)
	local clock = Clock.read()
	local done, said, state = Form.save(input.args.draft, input.args.v, input.values or {}, clock)
	if state == "changed" then
		return at(input, { view = "task", id = said }, CHANGED)
	elseif not done then
		return at(input, { view = "form", draft = input.args.draft, step = state }, said)
	end
	L.plan(done.id, done, clock)
	return at(input, { view = "task", id = done.id })
end

return P
