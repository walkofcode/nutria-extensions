local Api = require("./api")
local Text = require("./text")
local Ids = require("./ids")
local Write = require("./write")

local RELATE = [[mutation IssueRelationCreate($input: IssueRelationCreateInput!) {
 issueRelationCreate(input: $input) { success }
}]]
local kinds = {
	{ value = "related", title = "Related to" },
	{ value = "blocks", title = "Blocks" },
	{ value = "inverse", title = "Blocked by" },
	{ value = "duplicate", title = "Duplicate of" },
	{ value = "parent", title = "Set parent" },
}

local function append(children, node)
	local links = {}
	local function add(title, issue)
		if not issue then return end
		table.insert(links, { t = "action", key = `link-{#links + 1}`, icon = "chevron_right",
			title = `{title} · {issue.identifier} · {Text.short_title(issue.title)}`,
			action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = issue.id } } } })
	end
	add("Parent", node.parent)
	for _, child in Api.nodes_of(node.children) do add("Sub-issue", child) end
	for _, relation in Api.nodes_of(node.relations) do
		local titles = { blocks = "Blocks", related = "Related to", duplicate = "Duplicate of" }
		add(titles[relation.type] or "Related to", relation.relatedIssue)
	end
	for _, relation in Api.nodes_of(node.inverseRelations) do
		local titles = { blocks = "Blocked by", related = "Related to", duplicate = "Duplicated by" }
		add(titles[relation.type] or "Related to", relation.issue)
	end
	local actions = {}
	table.insert(actions, { t = "action", key = "add-child", icon = "plus", title = "Add sub-issue",
		action = { ["do"] = "ext.call", handler = "link_form", args = { issue = node.id, team = node.team and node.team.id, child = true } } })
	table.insert(actions, { t = "action", key = "add-link", icon = "branch", title = "Add relation",
		action = { ["do"] = "ext.call", handler = "link_form", args = { issue = node.id, team = node.team and node.team.id } } })
	table.insert(links, { t = "section", key = "add", row = true, children = actions })
	table.insert(children, { t = "section", key = "links", title = "Links", children = links })
end

local function form(input)
	local args = input.args
	local function field(key, title)
		return { t = "field", key = key, name = key, title = title, input = { kind = "text" } }
	end
	local forms = {
		{ t = "form", key = "child", title = "Add sub-issue", children = { field("title", "Title") },
			submit = { ["do"] = "ext.call", handler = "add_link",
				args = { issue = args.issue, team = args.team, child = Ids.new_id() } } },
		{ t = "form", key = "relation", title = "Add relation", children = {
			{ t = "field", key = "kind", name = "kind", title = "Relation",
				input = { kind = "select", options = kinds, value = "related" } },
			field("other", "Issue (for example ENG-42)"),
		}, submit = { ["do"] = "ext.call", handler = "add_link", args = { issue = args.issue } } },
	}
	return { tree = { t = "detail", title = "Links", children = { forms[if args.child then 1 else 2] } } }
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
