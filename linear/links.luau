local Words = require("./words")
local pair = Words.pair
local Api = require("./api")
local Text = require("./text")
local Ids = require("./lib/ids")
local Write = require("./write")

local RELATE = [[mutation IssueRelationCreate($input: IssueRelationCreateInput!) {
 issueRelationCreate(input: $input) { success }
}]]
local kinds = {
	{ value = "related", title = pair("Related to", "Relacionado con") },
	{ value = "blocks", title = pair("Blocks", "Bloquea a") },
	{ value = "inverse", title = pair("Blocked by", "Bloqueado por") },
	{ value = "duplicate", title = pair("Duplicate of", "Duplicado de") },
	{ value = "parent", title = pair("Set parent", "Establecer issue principal") },
}

local function append(children, node)
	local links = {}
	local function add(title, issue)
		if not issue then return end
		table.insert(links, { t = "action", key = `link-{#links + 1}`, icon = "chevron_right",
			title = pair(`{title.en} · {issue.identifier} · {Text.short_title(issue.title)}`,
				`{title.es} · {issue.identifier} · {Text.short_title(issue.title)}`),
			action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = issue.id } } } })
	end
	add(pair("Parent", "Issue principal"), node.parent)
	for _, child in Api.nodes_of(node.children) do add(pair("Sub-issue", "Subissue"), child) end
	for _, relation in Api.nodes_of(node.relations) do
		local titles = { blocks = pair("Blocks", "Bloquea a"), related = pair("Related to", "Relacionado con"), duplicate = pair("Duplicate of", "Duplicado de") }
		add(titles[relation.type] or pair("Related to", "Relacionado con"), relation.relatedIssue)
	end
	for _, relation in Api.nodes_of(node.inverseRelations) do
		local titles = { blocks = pair("Blocked by", "Bloqueado por"), related = pair("Related to", "Relacionado con"), duplicate = pair("Duplicated by", "Duplicado por") }
		add(titles[relation.type] or pair("Related to", "Relacionado con"), relation.issue)
	end
	local actions = {}
	table.insert(actions, { t = "action", key = "add-child", icon = "plus", title = pair("Add sub-issue", "Añadir subissue"),
		action = { ["do"] = "ext.call", handler = "link_form", args = { issue = node.id, team = node.team and node.team.id, child = true } } })
	table.insert(actions, { t = "action", key = "add-link", icon = "branch", title = pair("Add relation", "Añadir relación"),
		action = { ["do"] = "ext.call", handler = "link_form", args = { issue = node.id, team = node.team and node.team.id } } })
	table.insert(links, { t = "section", key = "add", row = true, children = actions })
	table.insert(children, { t = "section", key = "links", title = pair("Links", "Enlaces"), children = links })
end

local function form(input)
	local args = input.args
	local function field(key, title)
		return { t = "field", key = key, name = key, title = title, input = { kind = "text" } }
	end
	local forms = {
		{ t = "form", key = "child", title = pair("Add sub-issue", "Añadir subissue"), children = { field("title", pair("Title", "Título")) },
			submit = { ["do"] = "ext.call", handler = "add_link",
				args = { issue = args.issue, team = args.team, child = Ids.new_id() } }, submit_title = Words.save },
		{ t = "form", key = "relation", title = pair("Add relation", "Añadir relación"), children = {
			{ t = "field", key = "kind", name = "kind", title = pair("Relation", "Relación"),
				input = { kind = "select", options = kinds, value = "related" } },
			field("other", pair("Issue (for example ENG-42)", "Issue (por ejemplo, ENG-42)")),
		}, submit = { ["do"] = "ext.call", handler = "add_link", args = { issue = args.issue } }, submit_title = Words.save },
	}
	return { tree = { t = "detail", title = pair("Links", "Enlaces"), children = { forms[if args.child then 1 else 2] } } }
end

local function save(input)
	local args, values = input.args, input.values
	if args.child then
		local title = Text.trimmed(values.title)
		if title == "" then return nil, "Enter a title." end
		local child, why = Write.write("IssueCreate", Api.ISSUE_CREATE, { input = {
			id = args.child, teamId = args.team, parentId = args.issue, title = title,
		} }, "issueCreate")
		if child then Write.written(child) end
		return child, why
	end
	local other = Text.trimmed(values.other)
	if other == "" then return nil, "Enter an issue identifier." end
	if values.kind == "parent" then
		return Write.write("IssueUpdate", Api.ISSUE_UPDATE,
			{ id = args.issue, input = { parentId = other } }, "issueUpdate")
	end
	local inverse = values.kind == "inverse"
	return Write.write("IssueRelationCreate", RELATE, { input = {
		type = if inverse then "blocks" else values.kind,
		issueId = if inverse then other else args.issue,
		relatedIssueId = if inverse then args.issue else other,
	} }, "issueRelationCreate", false)
end

return { append = append, form = form, save = save }
