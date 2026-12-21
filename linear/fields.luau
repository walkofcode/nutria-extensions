-- Choices belong to the issue's team and project, not to the workspace-wide sync.
local Api = require("./api")
local Write = require("./write")
local Text = require("./text")
local json = require("./json")

local QUERY = [[query Issue($id: String!) {
 issue(id: $id) {
   id title url description estimate dueDate
   labels(first: 50) { nodes { id name } }
   project { id name projectMilestones(first: 50) { nodes { id name } } }
   projectMilestone { id name }
   cycle { id name number }
   team {
    projects(first: 50) { nodes { id name } }
    cycles(first: 50) { nodes { id name number } }
    labels(first: 50) { nodes { id name } }
   }
 }
}]]

local function name(node)
	return node and (node.name or (node.number and `Cycle {node.number}`)) or "None"
end

local function append(children, node)
	local names = {}
	for _, label in Api.nodes_of(node.labels) do table.insert(names, label.name) end
	for _, pair in {
		{ "Project", name(node.project) }, { "Milestone", name(node.projectMilestone) },
		{ "Cycle", name(node.cycle) }, { "Labels", if #names > 0 then table.concat(names, ", ") else "None" },
		{ "Estimate", tostring(node.estimate or "None") }, { "Due date", node.dueDate or "None" },
	} do
		table.insert(children, { t = "fact", key = string.lower(string.gsub(pair[1], " ", "-")),
			name = pair[1], value = pair[2] })
	end
	table.insert(children, { t = "action", key = "fields", icon = "sliders", title = "Edit fields",
		action = { ["do"] = "ext.call", handler = "fields", args = { issue = node.id } } })
end

local function form(input)
	local data = Api.graphql("Issue", QUERY, { id = input.args.issue })
	local node = data and data.issue
	if not node then return { notice = "Could not load the issue fields." } end
	local children, was = {}, {}
	local function field(key, title, kind, value, options)
		was[key] = value
		table.insert(children, { t = "field", name = key, key = key, title = title,
			input = { kind = kind, value = value, options = options } })
	end
	local function pick(key, title, list, current)
		local options = { { value = "-", title = "None" } }
		local seen = {}
		local function add(item)
			if item and not seen[item.id] then
				seen[item.id] = true
				table.insert(options, { value = item.id, title = name(item) })
			end
		end
		add(current)
		for _, item in Api.nodes_of(list) do add(item) end
		field(key, title, "select", current and current.id or "-", options)
	end
	field("title", "Title", "text", node.title)
	if #(node.description or "") <= 7600 then
		field("description", "Description", "textarea", node.description or "")
	else
		table.insert(children, { t = "item", key = "long", title = "This description is too long to edit here." })
		table.insert(children, { t = "action", key = "open", title = "Open in Linear",
			action = { ["do"] = "open_url", url = node.url } })
	end
	field("estimate", "Estimate", "text", tostring(node.estimate or ""))
	field("dueDate", "Due date (YYYY-MM-DD)", "text", node.dueDate or "")
	pick("projectId", "Project", node.team.projects, node.project)
	pick("projectMilestoneId", "Milestone in current project", node.project and node.project.projectMilestones, node.projectMilestone)
	pick("cycleId", "Cycle", node.team.cycles, node.cycle)
	pick("addedLabelIds", "Add label", node.team.labels)
	pick("removedLabelIds", "Remove label", node.labels)
	return { tree = { t = "detail", title = "Edit fields", children = {
		{ t = "form", key = "save-fields", title = "Save fields", children = children,
			submit = { ["do"] = "ext.call", handler = "save_fields", args = { issue = node.id, was = was } } },
	} } }
end

local function save(input)
	local update = {}
	for key, old in input.args.was do
		local value = input.values[key]
		if value == nil or old == value then continue end
		if key == "title" and Text.trimmed(value) == "" then return nil, "Enter a title." end
		if key == "estimate" and value ~= "" then
			value = tonumber(value)
			if not value or value % 1 ~= 0 or value < 0 or value > 64 then
				return nil, "Use a whole number from 0 to 64."
			end
		elseif key == "addedLabelIds" or key == "removedLabelIds" then
			if value == "-" then continue end
			value = { value }
		elseif key ~= "description" and key ~= "title" and (value == "-" or value == "") then
			value = json.null
		end
		update[key] = value
	end
	if update.projectId and update.projectMilestoneId and update.projectMilestoneId ~= json.null then
		return nil, "Save the project first, then choose a milestone."
	end
	if not next(update) then return nil, "No fields changed." end
	return Write.write("IssueUpdate", Api.ISSUE_UPDATE, { id = input.args.issue, input = update }, "issueUpdate")
end

return { append = append, form = form, save = save }
