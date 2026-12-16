-- What an issue looks like: its detail, its forms, and the card and panel of a chat linked to it.

local Account = require("./account")
local Ids = require("./ids")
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
	{ value = "0", title = "No priority" },
	{ value = "1", title = "Urgent" },
	{ value = "2", title = "High" },
	{ value = "3", title = "Medium" },
	{ value = "4", title = "Low" },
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
		{ value = you.id, title = `{you.name} (you)` },
		{ value = "none", title = "Unassigned" },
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
		then "Linear's teams aren't read yet: Refresh reads them"
		else `Nutria keeps no states or members for {key}: change it in Linear`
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
		title = "Change",
		children = {
			select_field("state", "State", state_options(team), picked.state),
			select_field(
				"assignee",
				"Assignee",
				assignee_options(team, { id = issue.assignee_id, name = issue.assignee }),
				picked.assignee
			),
			select_field("priority", "Priority", PRIORITIES, picked.priority),
		},
		submit = { ["do"] = "ext.call", handler = "edit", args = { issue = issue.id, was = was } },
	}
end

-- The first message of a chat started on `issue`: its title, its link and the start of its
-- description, then what to do.
local function first_message(issue)
	local parts = { issue.title, issue.url }
	if issue.description and issue.description ~= "" then
		table.insert(parts, "")
		table.insert(parts, issue.description)
	end
	table.insert(parts, "")
	table.insert(parts, "Work on this issue.")
	return table.concat(parts, "\n")
end

-- Start chat: New chat, filled in with `issue`'s first message and title, linked to it, where
-- the user picks the machine and the project.
local function start_chat(issue)
	return {
		t = "action",
		key = "start",
		title = "Start chat",
		icon = "compose",
		action = {
			["do"] = "chat.start",
			text = first_message(issue),
			title = `{issue.identifier} · {short_title(issue.title)}`,
			reference = `linear:{issue.identifier}`,
		},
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
		fact("state", "State", issue.state),
		fact("priority", "Priority", issue.priority),
		fact("assignee", "Assignee", issue.assignee or "Unassigned"),
		fact("team", "Team", issue.team),
	} do
		table.insert(children, f)
	end
	local updated = seconds(issue.updated)
	if updated then
		table.insert(children, fact("updated", "Updated", { { since = updated }, " ago" }))
	end
	if issue.description and issue.description ~= "" then
		table.insert(children, { t = "markdown", key = "description", text = issue.description })
	end
	if issue.description_cut then
		table.insert(children, { t = "item", key = "cut", title = "Cut at 1 KiB: the rest is in Linear" })
	end
	if issue.description_unread then
		table.insert(children, {
			t = "item",
			key = "unread",
			title = "Its description is too long to read here: open it in Linear",
		})
	end
	if said.changed then
		table.insert(children, { t = "item", key = "changed", title = said.changed })
		table.insert(children, {
			t = "action",
			key = "undo",
			title = "Undo",
			icon = "close",
			action = {
				["do"] = "ext.call",
				handler = "undo_edit",
				args = { issue = issue.id, back = said.back, to = said.to },
			},
		})
	end
	table.insert(children, change_form(issue, said.picked, said.was))
	table.insert(children, start_chat(issue))
	table.insert(children, {
		t = "action",
		key = "refresh",
		title = "Refresh",
		action = { ["do"] = "ext.call", handler = "open", args = { issue = issue.id, read = true } },
	})
	table.insert(children, {
		t = "action",
		key = "open",
		title = "Open in Linear",
		action = { ["do"] = "open_url", url = issue.url },
	})
	table.insert(children, {
		t = "action",
		key = "copy",
		title = "Copy link",
		action = { ["do"] = "copy", text = issue.url },
	})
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
		title = `New issue in {team.name}`,
		children = {
			{
				t = "form",
				key = "create",
				title = "",
				children = {
					text_field("title", "Title", "text", typed.title),
					text_field("description", "Description", "textarea", typed.description),
					select_field(
						"state",
						"State",
						states,
						typed.state or team.default or (states[1] and states[1].value)
					),
					select_field("assignee", "Assignee", assignee_options(team), typed.assignee or account().id),
					select_field("priority", "Priority", PRIORITIES, typed.priority or "0"),
				},
				submit = { ["do"] = "ext.call", handler = "create", args = { team = team.id, id = id } },
			},
		},
	}
end

-- What a creation whose answer was lost shows: no Create, so it isn't sent twice, and Check,
-- which reads Linear for the issue's id.
local function lost_creation(team, typed, id)
	return {
		t = "detail",
		title = `New issue in {team.name}`,
		children = {
			{
				t = "item",
				key = "lost",
				title = "Linear may have made it: check before creating it again",
			},
			{
				t = "action",
				key = "check",
				title = "Check in Linear",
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

-- Open issue: the issue's detail, pushed. An issue not kept is named by its identifier,
-- which `open` reads from Linear.
local function open_issue(id)
	return {
		t = "action",
		key = "open",
		title = "Open issue",
		icon = "panel_right",
		action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = id } } },
	}
end

-- The card of a chat linked to `identifier`: the issue's title, state and priority, Open
-- issue and Open in Linear; only its identifier and Open issue when it isn't kept.
local function issue_card(identifier, issue)
	if not issue then
		return { t = "card", title = identifier, children = { open_issue(identifier) } }
	end
	return {
		t = "card",
		title = `{issue.identifier} · {short_title(issue.title)}`,
		children = {
			fact("state", "State", issue.state),
			fact("priority", "Priority", issue.priority),
			open_issue(issue.id),
			{
				t = "action",
				key = "linear",
				title = "Open in Linear",
				action = { ["do"] = "open_url", url = issue.url },
			},
		},
	}
end

-- The panel member of a chat linked to `identifier`: the issue at length, read only, with Open
-- issue, which pushes the detail that changes it. It holds no form: a republish would take
-- what was picked in one away.
local function issue_member(identifier, issue)
	if not issue then
		return { t = "detail", title = identifier, children = { open_issue(identifier) } }
	end
	local children = {
		fact("state", "State", issue.state),
		fact("priority", "Priority", issue.priority),
		fact("assignee", "Assignee", issue.assignee or "Unassigned"),
		fact("team", "Team", issue.team),
	}
	if issue.description and issue.description ~= "" then
		table.insert(children, { t = "markdown", key = "description", text = issue.description })
	end
	if issue.description_cut then
		table.insert(children, { t = "item", key = "cut", title = "Cut at 1 KiB: the rest is in Linear" })
	end
	table.insert(children, open_issue(issue.id))
	return {
		t = "detail",
		title = `{issue.identifier} · {short_title(issue.title)}`,
		children = children,
	}
end

return {
	as_picked = as_picked,
	detail = detail,
	create_form = create_form,
	lost_creation = lost_creation,
	issue_card = issue_card,
	issue_member = issue_member,
}
