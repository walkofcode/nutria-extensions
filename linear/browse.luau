local Words = require("./words")
local pair = Words.pair
local Api = require("./api")
local Text = require("./text")
local entries = {
	{ "projects", pair("Projects", "Proyectos"), "projects", "id name url" },
	{ "milestones", pair("Milestones", "Hitos"), "projectMilestones", "id name targetDate project { name url }" },
	{ "cycles", pair("Cycles", "Ciclos"), "cycles", "id number name team { name } startsAt endsAt" },
	{ "documents", pair("Documents", "Documentos"), "documents", "id title url" },
	{ "teams", pair("Teams", "Equipos"), "teams", "id name key" },
}

local function board()
	return nutria.storage.get("layout") ~= "stacked"
end

-- Both layouts share the same group keys, issue actions and pagination paths.
local function groups(children)
	return { t = "section", key = "board", board = board(), children = children }
end

local function navigation()
	local columns = board()
	local function choice(key, title, icon, selected)
		return {
			t = "action", key = key, title = title,
			icon = if selected then "check" else icon,
			tone = if selected then "accent" else "neutral",
			action = { ["do"] = "ext.call", handler = "layout", args = { view = key } },
		}
	end
	local buttons = {
		choice("columns", pair("Board", "Tablero"), "panel_right", columns),
		choice("stacked", pair("Stacked list", "Lista vertical"), "chevron_down", not columns),
	}
	for _, entry in entries do
		table.insert(buttons, { t = "action", key = entry[1], title = entry[2],
			action = { ["do"] = "panel.open", call = { handler = "browse", args = { kind = entry[1] } } } })
	end
	return { t = "section", key = "browse", row = true, wide = true, children = buttons }
end

local function page(entry, after)
	local field = entry[3]
	local query = "query Browse($after: String) { " .. field .. "(first: 30, after: $after) { nodes { "
		.. entry[4] .. " } pageInfo { hasNextPage endCursor } } }"
	local data, why = Api.graphql("Browse", query, { after = after })
	if not data or not data[field] then error(`Could not load {entry[2].en} ({why or "missing results"}).`, 0) end
	return data[field]
end

local handlers = {}

local function document(id)
	local data, why = Api.graphql("ReadDocument",
		"query ReadDocument($id: String!) { document(id: $id) { id title content url } }", { id = id })
	if not data or not data.document then error(`Cannot read document ({why or "not found"}).`, 0) end
	return data.document
end

function handlers.read_document(input)
	local node = document(input.args.id)
	local children = { { t = "action", key = "open", title = pair("Open in Linear", "Abrir en Linear"),
		action = { ["do"] = "open_url", url = node.url } } }
	if node.content and node.content ~= "" then
		local excerpt = Text.first_bytes(node.content, 7600)
		table.insert(children, { t = "markdown", key = "body", text = excerpt })
		if #excerpt < #node.content then
			table.insert(children, { t = "item", key = "continued", title = pair("Continue reading in Linear", "Seguir leyendo en Linear") })
		end
	end
	return { tree = { t = "detail", title = Text.short_title(node.title), children = children } }
end

for _, entry in entries do
	handlers[entry[1]] = function(input)
		local args = input.args or {}
		if entry[1] == "documents" and args.id then return document(args.id) end
		return page(entry, args.after)
	end
end

function handlers.browse(input)
	for _, entry in entries do
		if entry[1] ~= input.args.kind then continue end
		local results = page(entry, input.args.after)
		local children = {}
		for i, node in results.nodes do
			local function heading(name)
				if node.project then name = `{node.project.name} · {name}` end
				if node.team then name = `{node.team.name} · {name}` end
				return Text.short_title(name)
			end
			local name = node.title or node.name
			local title = heading(name or `Cycle {node.number}`)
			local spanish = if name then title else heading(`Ciclo {node.number}`)
			local url = node.url or (node.project and node.project.url)
			if entry[1] == "documents" then
				table.insert(children, { t = "action", key = `entry-{i}`, title = title,
					action = { ["do"] = "panel.open", call = { handler = "read_document", args = { id = node.id } } } })
			elseif url then
				table.insert(children, { t = "action", key = `entry-{i}`, title = pair(`{title} · Open in Linear`, `{spanish} · Abrir en Linear`),
					action = { ["do"] = "open_url", url = url } })
			else
				table.insert(children, { t = "item", key = `entry-{i}`, title = if name then title else pair(title, spanish) })
			end
		end
		if #children == 0 then table.insert(children, { t = "empty", text = pair("No results", "Sin resultados") }) end
		if results.pageInfo and results.pageInfo.hasNextPage then
			table.insert(children, { t = "action", key = "next", title = pair("Next page", "Página siguiente"),
				action = { ["do"] = "ext.call", handler = "browse",
					args = { kind = entry[1], after = results.pageInfo.endCursor } } })
		end
		return { tree = { t = "detail", title = entry[2], children = children } }
	end
	error("Unknown collection", 0)
end

return { handlers = handlers, navigation = navigation, groups = groups }
