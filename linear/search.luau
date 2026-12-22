local Words = require("./words")
local pair = Words.pair
-- Window filters never change what sync keeps. Search the workspace, including issues outside
-- the local open set, with the same query for the panel and the CLI.
local Browse = require("./browse")
local Api = require("./api")
local Issues = require("./issues")
local Text = require("./text")
local json = require("./json")
local states = {
	{ "all", pair("All states", "Todos los estados") }, { "triage", pair("Triage", "Clasificación") }, { "started", pair("In progress", "En curso") },
	{ "unstarted", pair("Todo", "Por hacer") }, { "backlog", pair("Backlog", "Pendientes") }, { "completed", pair("Done", "Finalizados") }, { "canceled", pair("Canceled", "Cancelados") },
}

local function request(filters)
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then return nil, pair("Linear has asked us to wait.", "Linear nos ha pedido que esperemos.") end
	local filter = {}
	if filters.text then filter.title = { containsIgnoreCase = filters.text } end
	if filters.project then filter.project = { name = { eqIgnoreCase = filters.project } } end
	if filters.milestone then filter.projectMilestone = { name = { eqIgnoreCase = filters.milestone } } end
	if filters.state and filters.state ~= "all" then
		filter.state = { name = { eqIgnoreCase = filters.state } }
		for _, state in states do
			if state[1] == filters.state then filter.state = { type = { eq = filters.state } } end
		end
	end
	local mine = filters.mine == "yes" or filters.mine == true
	local args = { first = 50, filter = filter, orderBy = "updatedAt", after = filters.after }
	local data, why, answer
	if mine then
		data, why, answer = Api.graphql("AssignedIssues", Api.ASSIGNED, args)
	else
		data, why, answer = Api.graphql("Issues", Api.ISSUES, args)
	end
	if why == "limited" then nutria.storage.set("wait", Api.wait_after(answer, true)) end
	local page = data and (if mine then data.viewer and data.viewer.assignedIssues else data.issues)
	if not page then return nil, pair("Could not search Linear. Try again.", "No se pudo buscar en Linear. Vuelve a intentarlo.") end
	return page
end

-- Offer names in the bounded open set. Keep a saved choice visible even if the
-- last matching issue closed while this window was away.
local function options(key, title, window)
	local names, sorted = {}, {}
	for _, issue in Issues.issues() do
		local name = issue[key]
		if name and not names[name] and (key == "project" or not window.project or issue.project == window.project) then
			table.insert(sorted, name)
			names[name] = true
		end
	end
	table.sort(sorted)
	local choices = { { title = title, value = "-" } }
	local function add(name)
		table.insert(choices, { title = name, value = name })
	end
	if window[key] then add(window[key]) end
	for _, name in sorted do
		if name ~= window[key] then
			if #choices > 50 then return choices, true end
			add(name)
		end
	end
	return choices, false
end

local function form(window)
	local fields = {}
	local function field(key, title, options, default)
		table.insert(fields, { t = "field", key = key, name = key, title = title, input = {
			kind = if options then "select" else "text", options = options, value = window[key] or default,
		} })
	end
	local choices = {}
	for _, state in states do table.insert(choices, { value = state[1], title = state[2] }) end
	field("text", pair("Words in title", "Palabras del título"))
	local projects, moreProjects = options("project", pair("Any", "Cualquiera"), window)
	local milestones, moreMilestones = options("milestone", pair("Any", "Cualquiera"), window)
	field("project", pair("Project", "Proyecto"), projects, "-")
	field("milestone", pair("Milestone", "Hito"), milestones, "-")
	field("state", pair("State", "Estado"), choices, "all")
	field("mine", pair("Assignee", "Responsable"), {
		{ value = "no", title = pair("Anyone", "Cualquiera") }, { value = "yes", title = pair("Assigned to me", "Asignados a mí") },
	}, "no")
	local children = {
		{ t = "section", key = "criteria", row = true, children = { fields[2], fields[3], fields[4], fields[5] } },
		fields[1],
	}
	if moreProjects or moreMilestones then
		table.insert(children, { t = "item", key = "limit", title = pair("Showing 50 synced names per picker. Search other names with linear/search.", "Se muestran 50 nombres sincronizados por selector. Busca otros con linear/search.") })
	end
	return { t = "form", key = "filters", title = pair("Search Linear", "Buscar en Linear"), children = children,
		submit = { ["do"] = "ext.call", handler = "filter" }, submit_title = Words.search }
end

local function grouped(page)
	local groups, byName = {}, {}
	for _, node in page.nodes do
		local issue = Issues.summary(node)
		local name = issue.state or "Unknown"
		if not byName[name] then
			byName[name] = { state = name, issues = {} }
			table.insert(groups, byName[name])
		end
		table.insert(byName[name].issues, issue)
	end
	return { groups = groups, pageInfo = page.pageInfo }
end

local function draw(window)
	local page, why = request(window)
	local count = page and #page.nodes or 0
	local more = page and page.pageInfo and page.pageInfo.hasNextPage
	local number = if more then `{count}+` else tostring(count)
	local results = if count == 1 and not more then pair("1 result", "1 resultado")
		else pair(`{number} results`, `{number} resultados`)
	local children = { form(window), { t = "section", row = true, key = "results", children = {
		{ t = "badge", key = "count", text = results },
		{ t = "action", key = "clear", title = pair("Clear filters", "Quitar filtros"), icon = "close",
			action = { ["do"] = "ext.call", handler = "clear_filters" } },
	} } }
	table.insert(children, Browse.navigation())
	if not page or #page.nodes == 0 then
		table.insert(children, { t = "empty", key = "none", text = why or pair("No matching issues", "No hay issues que coincidan") })
	else
		local columns = {}
		for i, group in grouped(page).groups do
			local rows = {}
			for _, issue in group.issues do
				table.insert(rows, { t = "action", key = issue.identifier,
					title = `{issue.identifier} · {Text.short_title(issue.title)}`,
					action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = issue.id } } } })
			end
			table.insert(columns, { t = "section", key = `state-{i}`, title = group.issues[1].state or pair("Unknown", "Sin estado"), children = rows })
		end
		table.insert(children, Browse.groups(columns))
		if page.pageInfo and page.pageInfo.hasNextPage then
			table.insert(children, { t = "action", key = "next", title = pair("Next results", "Siguientes resultados"),
				action = { ["do"] = "ext.call", handler = "filter", args = { after = page.pageInfo.endCursor } } })
		end
	end
	return { t = "list", title = "Linear", children = children }
end

local function filter(input)
	local window = { search = true }
	for _, key in { "text", "project", "milestone", "state", "mine" } do
		local value = Text.trimmed((input.values or input.window or {})[key])
		if value ~= "" and not ((key == "project" or key == "milestone") and value == "-") then window[key] = value end
	end
	if input.window and input.window.project ~= window.project and window.milestone == input.window.milestone then
		window.milestone = nil
	end
	window.after = input.args and input.args.after
	if #json.encode(window) > 4000 then return { notice = "Shorten the search terms." } end
	return { window = window, tree = draw(window) }
end

local function tool(input)
	local page, why = request(input.args or {})
	if not page then error(why.en, 0) end
	return page
end

return { board = function(input) return grouped(tool(input)) end, form = form, draw = draw, filter = filter, tool = tool }
