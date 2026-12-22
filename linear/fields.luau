local Words = require("./words")
local pair = Words.pair
-- Choices belong to the issue's team and project, not to the workspace-wide sync.
local Api = require("./api")
local Write = require("./write")
local Text = require("./text")
local json = require("./json")

-- What a form with a long description may take of a tree's 256 KiB, encoded: the rest is for
-- what Nutria may write longer than `json` does.
local FORM_BYTES = 252 * 1024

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

-- The same without the description, for one too long to read whole within a run.
local WITHOUT_DESCRIPTION = string.gsub(QUERY, "url description", "url", 1)

local function name(node)
	return node and (node.name or (node.number and pair(`Cycle {node.number}`, `Ciclo {node.number}`))) or pair("None", "Sin definir")
end

local function append(children, node)
	local names = {}
	for _, label in Api.nodes_of(node.labels) do table.insert(names, label.name) end
	for _, field in {
		{ pair("Project", "Proyecto"), name(node.project) }, { pair("Milestone", "Hito"), name(node.projectMilestone) },
		{ pair("Cycle", "Ciclo"), name(node.cycle) }, { pair("Labels", "Etiquetas"), if #names > 0 then table.concat(names, ", ") else pair("None", "Sin definir") },
		{ pair("Estimate", "Estimación"), if node.estimate then tostring(node.estimate) else pair("None", "Sin definir") }, { pair("Due date", "Fecha límite"), node.dueDate or pair("None", "Sin definir") },
	} do
		table.insert(children, { t = "fact", key = string.lower(string.gsub(field[1].en, " ", "-")),
			name = field[1], value = field[2] })
	end
	table.insert(children, { t = "action", key = "fields", icon = "sliders", title = pair("Edit fields", "Editar campos"),
		action = { ["do"] = "ext.call", handler = "fields", args = { issue = node.id } } })
end

-- The form that edits `node`'s fields; `long`, without its description, which Linear edits.
local function draw(node, long)
	local children, was = {}, {}
	local function field(key, title, kind, value, options)
		was[key] = value
		table.insert(children, { t = "field", name = key, key = key, title = title,
			input = { kind = kind, value = value, options = options } })
	end
	local function pick(key, title, list, current)
		local options = { { value = "-", title = pair("None", "Sin definir") } }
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
	field("title", pair("Title", "Título"), "text", node.title)
	if not long then
		field("description", pair("Description", "Descripción"), "textarea", node.description or "")
	else
		table.insert(children, { t = "item", key = "long", title = pair("This description is too long to edit here.", "La descripción es demasiado larga para editarla aquí.") })
		table.insert(children, { t = "action", key = "open", title = pair("Open in Linear", "Abrir en Linear"),
			action = { ["do"] = "open_url", url = node.url } })
	end
	field("estimate", pair("Estimate", "Estimación"), "text", tostring(node.estimate or ""))
	field("dueDate", pair("Due date (YYYY-MM-DD)", "Fecha límite (AAAA-MM-DD)"), "text", node.dueDate or "")
	pick("projectId", pair("Project", "Proyecto"), node.team.projects, node.project)
	pick("projectMilestoneId", pair("Milestone in current project", "Hito del proyecto actual"), node.project and node.project.projectMilestones, node.projectMilestone)
	pick("cycleId", pair("Cycle", "Ciclo"), node.team.cycles, node.cycle)
	pick("addedLabelIds", pair("Add label", "Añadir etiqueta"), node.team.labels)
	pick("removedLabelIds", pair("Remove label", "Quitar etiqueta"), node.labels)
	return { t = "detail", title = pair("Edit fields", "Editar campos"), children = {
		{ t = "form", key = "save-fields", title = pair("Save fields", "Guardar campos"), children = children,
			submit = { ["do"] = "ext.call", handler = "save_fields", args = { issue = node.id, was = was } },
			submit_title = Words.save },
	} }
end

-- The form, with the description when it fits: the tree holds it twice, in its field and in
-- what Save compares it with, so both count, as they are encoded.
local function form(input)
	local variables = { id = input.args.issue }
	local data, why = Api.graphql("Issue", QUERY, variables, Api.DESCRIPTION_ANSWER_BYTES)
	local long = why == "large" or why == "too_large"
	if long then data = Api.graphql("Issue", WITHOUT_DESCRIPTION, variables) end
	local node = data and data.issue
	if not node then return { notice = "Could not load the issue fields." } end
	local short = draw(node, true)
	if not long then
		long = #json.encode(short) + 2 * #json.encode(node.description or "") > FORM_BYTES
	end
	return { tree = if long then short else draw(node, false) }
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
