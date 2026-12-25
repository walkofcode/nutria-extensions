local Words = require("./words")
local pair = Words.pair
local Discussion = require("./discussion")
-- What an issue looks like: its detail and its forms.

local Account = require("./account")
local Ids = require("./lib/ids")
local Teams = require("./teams")
local Text = require("./text")

local account = Account.account
local new_id = Ids.new_id
local team_named = Teams.team_named
local WHOLE_TITLE_BYTES = Text.WHOLE_TITLE_BYTES
local first_bytes = Text.first_bytes
local seconds = Text.seconds
local short_title = Text.short_title

-- Linear's priorities, as a select offers them: the value is the number Linear takes.
local PRIORITIES = {
	{ value = "0", title = Words.priority("No priority") },
	{ value = "1", title = Words.priority("Urgent") },
	{ value = "2", title = Words.priority("High") },
	{ value = "3", title = Words.priority("Medium") },
	{ value = "4", title = Words.priority("Low") },
}

-- The order a team's states are offered in, by type, then by position.
local STATE_ORDER = {
	triage = 1,
	backlog = 2,
	unstarted = 3,
	started = 4,
	completed = 5,
	canceled = 6,
}

-- A fact of an issue's detail.
local function fact(key, name, value)
	return { t = "fact", key = key, name = name, value = value }
end

-- A select field of a form: `options` as `{ value, title }`, at `value`.
local function select_field(name, title, options, value)
	return {
		t = "field",
		key = name,
		name = name,
		title = title,
		input = { kind = "select", options = options, value = value },
	}
end

-- A team's states as a select offers them: by type, then by position.
local function state_options(team)
	local states = {}
	for _, state in (team.states or {}) do
		table.insert(states, state)
	end
	table.sort(states, function(a, b)
		local ta, tb = STATE_ORDER[a.type] or 99, STATE_ORDER[b.type] or 99
		if ta ~= tb then
			return ta < tb
		end
		return (a.position or 0) < (b.position or 0)
	end)
	local options = {}
	for _, state in states do
		table.insert(options, { value = state.id, title = state.name })
	end
	return options
end

-- Whom an issue of `team` may be assigned to, as a select offers them: you, Unassigned, then
-- the team's members by name, and `also` (an issue's assignee) when it is none of them.
local function assignee_options(team, also)
	local you = account()
	local options = {
		{ value = you.id, title = pair(`{you.name} (you)`, `{you.name} (tú)`) },
		{ value = "none", title = pair("Unassigned", "Sin asignar") },
	}
	local members = {}
	for _, member in (team.members or {}) do
		if member.id ~= you.id then
			table.insert(members, member)
		end
	end
	table.sort(members, function(a, b)
		return tostring(a.name) < tostring(b.name)
	end)
	for _, member in members do
		table.insert(options, { value = member.id, title = member.name })
	end
	if also and also.id and also.id ~= you.id then
		local listed = false
		for _, member in members do
			listed = listed or member.id == also.id
		end
		if not listed then
			table.insert(options, { value = also.id, title = also.name })
		end
	end
	return options
end

-- What an issue has now, as the change form's fields say it.
local function as_picked(issue)
	return {
		state = issue.state_id,
		assignee = issue.assignee_id or "none",
		priority = tostring(issue.priority_n or 0),
	}
end

-- The line a detail shows in place of a form when its team isn't kept: none is read yet, or
-- not this one.
local function no_team(key)
	local said = if nutria.storage.get("teams") == nil
		then pair("Linear's teams aren't read yet: Refresh reads them", "Pulsa Actualizar para cargar los equipos de Linear.")
		else pair(`Nutria keeps no states or members for {key}: change it in Linear`,
			`Nutria no tiene estados ni miembros de {key}. Haz el cambio en Linear.`)
	return { t = "item", key = "no-team", title = said }
end

-- The form that changes an issue's state, assignee and priority, each field at `picked` and
-- its submit naming `was`, what each was picked against: what the issue has, unless a form
-- answered again keeps a pick the user made. So `edit` sends only what the user changed.
local function change_form(issue, picked, was)
	local team = team_named(issue.team)
	if not team then
		return no_team(issue.team)
	end
	was = was or as_picked(issue)
	picked = picked or was
	return {
		t = "form",
		key = "change",
		title = pair("Change", "Cambiar"),
		children = {
			select_field("state", pair("State", "Estado"), state_options(team), picked.state),
			select_field(
				"assignee",
				pair("Assignee", "Responsable"),
				assignee_options(team, { id = issue.assignee_id, name = issue.assignee }),
				picked.assignee
			),
			select_field("priority", pair("Priority", "Prioridad"), PRIORITIES, picked.priority),
		},
		submit = { ["do"] = "ext.call", handler = "edit", args = { issue = issue.id, was = was } },
		submit_title = Words.save,
	}
end

-- What an issue is at length, as `open` and the writes answer it: its facts and description,
-- what a change just made (`said.changed`, with Undo from `said.back` to `said.to`), the form
-- that changes it (at `said.picked`, against `said.was`), and Refresh and its links.
local function detail(issue, said)
	said = said or {}
	local children = {}
	-- A title past what a heading shows is shown at length, within a node's 8 KiB.
	if short_title(issue.title) ~= issue.title then
		table.insert(children, {
			t = "item",
			key = "title",
			title = (first_bytes(issue.title, WHOLE_TITLE_BYTES)),
		})
	end
	for _, f in {
		fact("state", pair("State", "Estado"), issue.state),
		fact("priority", pair("Priority", "Prioridad"), Words.priority(issue.priority)),
		fact("assignee", pair("Assignee", "Responsable"), issue.assignee or pair("Unassigned", "Sin asignar")),
		fact("team", pair("Team", "Equipo"), issue.team),
	} do
		table.insert(children, f)
	end
	local updated = seconds(issue.updated)
	if updated then
		table.insert(children, fact("updated", pair("Updated", "Actualizado"), { pair("", "hace "), { since = updated }, pair(" ago", "") }))
	end
	if issue.description and issue.description ~= "" then
		table.insert(children, { t = "markdown", key = "description", text = issue.description })
	end
	if issue.description_cut then
		table.insert(children, { t = "item", key = "cut", title = pair("Cut at 1 KiB: the rest is in Linear", "Se muestra el primer KiB. Lee el resto en Linear.") })
	end
	if issue.description_unread then
		table.insert(children, {
			t = "item",
			key = "unread",
			title = pair("Its description is too long to read here: open it in Linear", "La descripción es demasiado larga. Ábrela en Linear."),
		})
	end
	if said.changed then
		table.insert(children, { t = "item", key = "changed", title = said.changed })
		table.insert(children, {
			t = "action",
			key = "undo",
			title = pair("Undo", "Deshacer"),
			icon = "close",
			action = {
				["do"] = "ext.call",
				handler = "undo_edit",
				args = { issue = issue.id, back = said.back, to = said.to },
			},
		})
	end
	Discussion.append(children, issue, said.before)
	table.insert(children, change_form(issue, said.picked, said.was))
	local buttons = {}
	table.insert(buttons, {
		t = "action", key = "attach", title = pair("Attach file", "Adjuntar archivo"), icon = "paperclip",
		action = { ["do"] = "ext.call", handler = "pick_file",
			args = { file_tool = "attach", args = { issue = issue.identifier } } },
	})
	table.insert(buttons, {
		t = "action",
		key = "refresh", icon = "clock",
		title = pair("Refresh", "Actualizar"),
		action = { ["do"] = "ext.call", handler = "open", args = { issue = issue.id, read = true } },
	})
	table.insert(buttons, {
		t = "action",
		key = "open",
		title = pair("Open in Linear", "Abrir en Linear"),
		action = { ["do"] = "open_url", url = issue.url },
	})
	table.insert(buttons, {
		t = "action",
		key = "copy",
		title = pair("Copy link", "Copiar enlace"),
		action = { ["do"] = "copy", text = issue.url },
	})
	table.insert(children, { t = "section", key = "actions", row = true, children = buttons })
	return {
		t = "detail",
		title = `{issue.identifier} · {short_title(issue.title)}`,
		children = children,
	}
end

-- A text field of a form, holding `value`.
local function text_field(name, title, kind, value)
	return {
		t = "field",
		key = name,
		name = name,
		title = title,
		input = { kind = kind, value = value },
	}
end

-- The form that creates an issue in `team`, at what was `typed` (and picked) before, if
-- anything: its default state first, you as the assignee, and No priority. Its submit names
-- the id the issue will have: `id`, or a new one.
local function create_form(team, typed, id)
	typed = typed or {}
	id = id or new_id()
	local states = {}
	for _, option in state_options(team) do
		if option.value == team.default then
			table.insert(states, 1, option)
		else
			table.insert(states, option)
		end
	end
	return {
		t = "detail",
		title = pair(`New issue in {team.name}`, `Nuevo issue en {team.name}`),
		children = {
			{
				t = "form",
				key = "create",
				title = "",
				children = {
					text_field("title", pair("Title", "Título"), "text", typed.title),
					text_field("description", pair("Description", "Descripción"), "textarea", typed.description),
					select_field(
						"state",
						pair("State", "Estado"),
						states,
						typed.state or team.default or (states[1] and states[1].value)
					),
					select_field("assignee", pair("Assignee", "Responsable"), assignee_options(team), typed.assignee or account().id),
					select_field("priority", pair("Priority", "Prioridad"), PRIORITIES, typed.priority or "0"),
				},
				submit = { ["do"] = "ext.call", handler = "create", args = { team = team.id, id = id } },
				submit_title = Words.save,
			},
		},
	}
end

-- What a creation whose answer was lost shows: no Create, so it isn't sent twice, and Check,
-- which reads Linear for the issue's id.
local function lost_creation(team, typed, id)
	return {
		t = "detail",
		title = pair(`New issue in {team.name}`, `Nuevo issue en {team.name}`),
		children = {
			{
				t = "item",
				key = "lost",
				title = pair("Linear may have made it: check before creating it again", "Es posible que Linear ya lo haya creado. Compruébalo antes de volver a crearlo."),
			},
			{
				t = "action",
				key = "check",
				title = pair("Check in Linear", "Comprobar en Linear"),
				icon = "branch",
				action = {
					["do"] = "ext.call",
					handler = "check_created",
					args = { team = team.id, id = id, typed = typed },
				},
			},
		},
	}
end

return {
	as_picked = as_picked,
	detail = detail,
	create_form = create_form,
	lost_creation = lost_creation,
}
