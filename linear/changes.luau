-- What the detail and the form of a new issue call: open, change, undo and create.

local json = require("./json")
local Account = require("./account")
local Api = require("./api")
local Issues = require("./issues")
local List = require("./list")
local Teams = require("./teams")
local Text = require("./text")
local Views = require("./views")
local Words = require("./words")
local pair = Words.pair
local Write = require("./write")

local account = Account.account
local refused = Account.refused
local ISSUE_CREATE = Api.ISSUE_CREATE
local ISSUE_QUERY = Api.ISSUE_QUERY
local ISSUE_UPDATE = Api.ISSUE_UPDATE
local graphql = Api.graphql
local issues = Issues.issues
local named_teams = Issues.named_teams
local summary = Issues.summary
local budget = List.budget
local of_kind = List.of_kind
local rows = List.rows
local kept_teams = Teams.kept_teams
local read_teams = Teams.read_teams
local first_kib = Text.first_kib
local trimmed = Text.trimmed
local as_picked = Views.as_picked
local create_form = Views.create_form
local detail = Views.detail
local lost_creation = Views.lost_creation
local CREATE_MAYBE = Words.CREATE_MAYBE
local KEY_REFUSED = Words.KEY_REFUSED
local UNREACHABLE = Words.UNREACHABLE
local asks_to_wait = Words.asks_to_wait
local read_one = Write.read_one
local shown_now = Write.shown_now
local write = Write.write
local written = Write.written

local Discussion = require("./discussion")
local handlers = { compose = Discussion.compose }

local Fields = require("./fields")
handlers.fields = Fields.form

function handlers.save_fields(input)
	local node, why = Fields.save(input)
	if not node then return { notice = why } end
	local issue = written(node)
	return { tree = detail(read_one(issue.id) or issue), notice = "Saved fields" }
end

local Links = require("./links")
handlers.link_form = Links.form

function handlers.add_link(input)
	local made, why = Links.save(input)
	if not made then return { notice = why } end
	local answer = handlers.open({ args = { issue = input.args.issue } })
	answer.notice = answer.notice or "Link added"
	return answer
end

function handlers.post_comment(input)
	local made, why = Discussion.post(input)
	if not made then return { notice = why } end
	local answer = handlers.open({ args = { issue = input.args.issue } })
	answer.notice = answer.notice or "Comment saved"
	return answer
end

-- What a change made, field by field from `before` to `after`, as a line says it.
local function changes(fields, before, after, spanish)
	local said = {}
	for _, f in fields do
		if f == "state" then
			local name = if spanish then "Estado" else "State"
			table.insert(said, `{name} {before.state} → {after.state}`)
		elseif f == "assignee" then
			local name = if spanish then "Responsable" else "Assignee"
			local none = if spanish then "Sin asignar" else "Unassigned"
			table.insert(said, `{name} {before.assignee or none} → {after.assignee or none}`)
		elseif f == "priority" then
			local function label(value)
				local word = Words.priority(value)
				return if type(word) == "table" and spanish then word.es else value
			end
			local name = if spanish then "Prioridad" else "Priority"
			table.insert(said, `{name} {label(before.priority)} → {label(after.priority)}`)
		end
	end
	return table.concat(said, ", ")
end

-- The fields of a change, in the order they are said.
local CHANGED = { "state", "assignee", "priority" }

-- What a change sends Linear for `field` at `value`, into `input`.
local function put(input, field, value)
	if field == "state" then
		input.stateId = value
	elseif field == "assignee" then
		input.assigneeId = if value == "none" then json.null else value
	elseif field == "priority" then
		input.priority = tonumber(value)
	end
end

-- `{ issue, read }`: issue `issue`'s detail, from what is kept, or read from Linear (`read`,
-- or an issue not kept). With no team kept, Refresh reads them too.
function handlers.open(input)
	local args = input.args or {}
	local issue = issues()[args.issue]
	local said = nil
	if args.read or not issue then
		local fresh, why = read_one(args.issue)
		issue, said = fresh or issue, why
		if args.read and nutria.storage.get("teams") == nil and not why then
			read_teams(account(), named_teams())
		end
	end
	if not issue then
		return { notice = said }
	end
	return { tree = detail(issue, { before = args.before }), notice = said }
end

-- `{ issue, was }` with the form's values: sends Linear what differs from `was`, keeps and
-- shows it, and answers the detail saying what changed, with Undo. A change that fails answers
-- the form with what was picked, and why.
function handlers.edit(input)
	local args, values = input.args or {}, input.values or {}
	local issue = issues()[args.issue] or read_one(args.issue)
	if not issue then
		return { notice = UNREACHABLE }
	end
	local was = args.was or as_picked(issue)
	local picked = {}
	local changed, update = {}, {}
	-- The form answered again: a field the user changed keeps its pick and what it was picked
	-- against; one left is drawn at what is kept now, so a Save never sends it over a change
	-- made since.
	local current = as_picked(issue)
	local again = { picked = {}, was = {} }
	for _, f in CHANGED do
		picked[f] = if type(values[f]) == "string" then values[f] else was[f]
		if picked[f] ~= was[f] then
			table.insert(changed, f)
			put(update, f, picked[f])
			again.picked[f], again.was[f] = picked[f], was[f]
		else
			again.picked[f], again.was[f] = current[f], current[f]
		end
	end
	if #changed == 0 then
		return { tree = detail(issue, again), notice = "Nothing changed" }
	end
	local node, why =
		write("IssueUpdate", ISSUE_UPDATE, { id = issue.id, input = update }, "issueUpdate")
	if not node then
		return { tree = detail(issue, again), notice = why }
	end
	local now = written(node)
	local back, to = {}, {}
	for _, f in changed do
		back[f], to[f] = was[f], picked[f]
	end
	return {
		tree = detail(now, {
			changed = pair("Changed: " .. changes(changed, issue, now),
				"Cambios: " .. changes(changed, issue, now, true)),
			back = back,
			to = to,
		}),
	}
end

-- `{ issue, back, to }`: reads the issue, and puts back each field a change set (`to`) that
-- still has it; one changed in Linear since is left, and said.
function handlers.undo_edit(input)
	local args = input.args or {}
	local now, why = read_one(args.issue)
	if not now then
		local kept = issues()[args.issue]
		return { tree = kept and detail(kept), notice = why }
	end
	local current = as_picked(now)
	local to, back = args.to or {}, args.back or {}
	local put_back, left, update = {}, {}, {}
	for _, f in CHANGED do
		if to[f] ~= nil then
			if current[f] == to[f] then
				table.insert(put_back, f)
				put(update, f, back[f])
			else
				table.insert(left, f)
			end
		end
	end
	if #put_back == 0 then
		return {
			tree = detail(now),
			notice = `{now.identifier} changed in Linear since: nothing was undone`,
		}
	end
	local node, failed =
		write("IssueUpdate", ISSUE_UPDATE, { id = now.id, input = update }, "issueUpdate")
	if not node then
		return { tree = detail(now), notice = failed }
	end
	local undone = written(node)
	local said = "Undone: " .. changes(put_back, now, undone)
	if #left > 0 then
		local names = {}
		for _, f in left do
			table.insert(names, string.upper(string.sub(f, 1, 1)) .. string.sub(f, 2))
		end
		local which = table.concat(names, " and ")
		said ..= if #left == 1
			then `. {which} changed in Linear since, so it was left as it is`
			else `. {which} changed in Linear since, so they were left as they are`
	end
	return { tree = detail(undone), notice = said }
end

-- `{ team, read }`: the form for a new issue in `team`, or in the one team kept; with several,
-- the teams to pick from. With none kept, it says so, and `read` reads them.
function handlers.new_issue(input)
	local args = input.args or {}
	local said = nil
	if args.read then
		local why = read_teams(account(), named_teams())
		said = if why then UNREACHABLE else nil
	end
	local teams = kept_teams()
	for _, team in teams do
		if team.id == args.team then
			return { tree = create_form(team), notice = said }
		end
	end
	if #teams == 0 then
		return {
			tree = {
				t = "detail",
				title = pair("New issue", "Nuevo issue"),
				children = {
					{
						t = "item",
						key = "no-team",
						title = pair("Linear's teams aren't read yet: read them to create an issue", "Carga los equipos de Linear para crear un issue."),
					},
					{
						t = "action",
						key = "read",
						title = pair("Read Linear's teams", "Cargar equipos de Linear"),
						icon = "branch",
						action = { ["do"] = "ext.call", handler = "new_issue", args = { read = true } },
					},
				},
			},
			notice = said,
		}
	elseif #teams == 1 then
		return { tree = create_form(teams[1]), notice = said }
	end
	local children = {}
	for _, team in teams do
		table.insert(children, {
			t = "action",
			key = team.key,
			title = team.name,
			action = { ["do"] = "panel.open", call = { handler = "new_issue", args = { team = team.id } } },
		})
	end
	return { tree = { t = "detail", title = pair("New issue", "Nuevo issue"), children = children }, notice = said }
end

-- `{ team }` with the form's values: creates the issue (`IssueCreate`), keeps and shows it if
-- the list holds it, and answers its detail. An empty title sends nothing; a creation that
-- fails answers the form with what was typed and picked, and why.
function handlers.create(input)
	local args, values = input.args or {}, input.values or {}
	local team = nil
	for _, kept in kept_teams() do
		if kept.id == args.team then
			team = kept
		end
	end
	if not team then
		return { notice = "Nutria keeps no such team: open New issue again" }
	end
	local text = function(name)
		return if type(values[name]) == "string" then values[name] else nil
	end
	local typed = {
		title = text("title"),
		description = text("description"),
		state = text("state"),
		assignee = text("assignee"),
		priority = text("priority"),
	}
	local title = trimmed(typed.title)
	if title == "" then
		return { tree = create_form(team, typed), notice = "Give the issue a title" }
	end
	local made = { id = args.id, teamId = team.id, title = title, stateId = typed.state }
	made.priority = tonumber(typed.priority or "0") or 0
	if typed.description and typed.description ~= "" then
		made.description = typed.description
	end
	if typed.assignee and typed.assignee ~= "none" then
		made.assigneeId = typed.assignee
	end
	local node, why, maybe = write("IssueCreate", ISSUE_CREATE, { input = made }, "issueCreate")
	if maybe then
		return { tree = lost_creation(team, typed, args.id), notice = CREATE_MAYBE }
	elseif not node then
		return { tree = create_form(team, typed, args.id), notice = why }
	end
	local issue = summary(node)
	issue.description, issue.description_cut = first_kib(made.description)
	shown_now(issue)
	return { tree = detail(issue), notice = `Created {issue.identifier}` }
end

-- `{ team, id, typed }`: whether Linear made the issue a creation whose answer was lost sent,
-- read by its id: its detail if it did, the form again (with that id) if it didn't, and the
-- same check, saying why, while Linear can't be asked.
function handlers.check_created(input)
	local args = input.args or {}
	local team = nil
	for _, kept in kept_teams() do
		if kept.id == args.team then
			team = kept
		end
	end
	if not team then
		return { notice = "Nutria keeps no such team: open New issue again" }
	end
	local typed = args.typed or {}
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then
		return { tree = lost_creation(team, typed, args.id), notice = asks_to_wait(wait) }
	end
	local data, why, answer = graphql("Issue", ISSUE_QUERY, { id = args.id })
	local node = data and data.issue
	if type(node) == "table" then
		local issue = summary(node)
		issue.description, issue.description_cut = first_kib(typed.description)
		shown_now(issue)
		return { tree = detail(issue), notice = `Created {issue.identifier}` }
	end
	-- Linear answered, and has no issue of that id: it never made it.
	if why == "unreachable" and answer and answer.status < 500 then
		return {
			tree = create_form(team, typed, args.id),
			notice = "Linear has no such issue yet: create it again",
		}
	end
	if why == "refused" then
		refused(account(), nutria.secrets.set_at("token"))
		return { tree = lost_creation(team, typed, args.id), notice = KEY_REFUSED }
	end
	return { tree = lost_creation(team, typed, args.id), notice = UNREACHABLE }
end

-- The rest of a section of the list: `{ type, after }`.
function handlers.more(input)
	local args = input.args or {}
	local list = of_kind(issues(), args.type)
	return { tree = { t = "list", children = rows(list, args.type, tonumber(args.after) or 0, budget()) } }
end

return handlers
