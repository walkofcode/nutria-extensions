-- Window filters never change what sync keeps. Search the workspace, including issues outside
-- the local open set, with the same query for the panel and the CLI.
local Api = require("./api")
local Issues = require("./issues")
local Text = require("./text")
local json = require("./json")
local states = {
	{ "all", "All states" }, { "triage", "Triage" }, { "started", "In progress" },
	{ "unstarted", "Todo" }, { "backlog", "Backlog" }, { "completed", "Done" }, { "canceled", "Canceled" },
}

local function request(filters)
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then return nil, "Linear has asked us to wait." end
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
	if not page then return nil, "Could not search Linear. Try again." end
	return page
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
	field("text", "Words in title")
	field("project", "Project name")
	field("milestone", "Milestone name")
	field("state", "State", choices, "all")
	field("mine", "Assignee", {
		{ value = "no", title = "Anyone" }, { value = "yes", title = "Assigned to me" },
	}, "no")
	return { t = "form", key = "filters", title = "Search Linear", children = fields,
		submit = { ["do"] = "ext.call", handler = "filter" } }
end

local function draw(window)
	local page, why = request(window)
	local children = { form(window), { t = "action", key = "clear", title = "Clear filters",
		action = { ["do"] = "ext.call", handler = "clear_filters" } } }
	if not page or #page.nodes == 0 then
		table.insert(children, { t = "empty", key = "none", text = why or "No matching issues" })
	else
		for _, node in page.nodes do
			local issue = Issues.summary(node)
			table.insert(children, { t = "action", key = issue.identifier,
				title = `{issue.identifier} · {Text.short_title(issue.title)} · {issue.state}`,
				action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = issue.id } } } })
		end
		if page.pageInfo and page.pageInfo.hasNextPage then
			table.insert(children, { t = "action", key = "next", title = "Next results",
				action = { ["do"] = "ext.call", handler = "filter", args = { after = page.pageInfo.endCursor } } })
		end
	end
	return { t = "list", title = "Linear", children = children }
end

local function filter(input)
	local window = { search = true }
	for _, key in { "text", "project", "milestone", "state", "mine" } do
		local value = Text.trimmed((input.values or input.window or {})[key])
		if value ~= "" then window[key] = value end
	end
	window.after = input.args and input.args.after
	if #json.encode(window) > 4000 then return { notice = "Shorten the search terms." } end
	return { window = window, tree = draw(window) }
end

local function tool(input)
	local page, why = request(input.args or {})
	if not page then error(why, 0) end
	return page
end

return { form = form, draw = draw, filter = filter, tool = tool }
