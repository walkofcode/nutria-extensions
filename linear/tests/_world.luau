-- What stands in for Linear and for Nutria's chats: what the tests say is there, and what was
-- asked of it.

local json = require("../json")

local world = {}

local STATES = {
	{ id = "s-todo", name = "Todo", type = "unstarted", position = 1 },
	{ id = "s-review", name = "In review", type = "started", position = 3 },
	{ id = "s-doing", name = "In progress", type = "started", position = 2 },
	{ id = "s-done", name = "Done", type = "completed", position = 4 },
}

-- An issue as Linear gives it: `ENG-<n>`, yours, in Todo.
function world.issue(n, with)
	local issue = {
		id = `i-{n}`,
		identifier = `ENG-{n}`,
		title = `Example issue {n}`,
		priority = 3,
		priorityLabel = "Medium",
		url = `https://linear.app/example/issue/ENG-{n}`,
		updatedAt = string.format("2026-01-02T10:00:%02d.000Z", n),
		state = STATES[1],
		assignee = { id = "u-1", name = "Sam Example" },
		team = { key = "ENG" },
	}
	for field, value in with or {} do
		issue[field] = value
	end
	return issue
end

-- A Linear that holds `issues`. `asked` keeps each operation's name and variables; `fail`, set
-- by a test, answers an operation in its place; `comments` are those written, by id.
function world.linear(issues)
	local linear = { issues = issues, asked = {}, fail = nil, comments = {} }
	local function found(id)
		for _, issue in linear.issues do
			if issue.id == id or issue.identifier == id then
				return issue
			end
		end
		return nil
	end
	local function page(nodes)
		return { nodes = nodes, pageInfo = { hasNextPage = false } }
	end
	local answers = {
		Viewer = function()
			return { viewer = { id = "u-1", name = "Sam Example" } }
		end,
		Teams = function()
			local team = {
				id = "t-eng",
				key = "ENG",
				name = "Engineering",
				states = { nodes = STATES },
				defaultIssueState = { id = "s-todo" },
				members = { nodes = { { id = "u-1", name = "Sam Example" }, { id = "u-2", name = "Alex Example" } } },
			}
			return { teams = { nodes = {} }, viewer = { teams = { nodes = { team } } } }
		end,
		NewestChange = function()
			local newest = nil
			for _, issue in linear.issues do
				newest = if newest and newest > issue.updatedAt then newest else issue.updatedAt
			end
			return { issues = { nodes = if newest then { { updatedAt = newest } } else {} } }
		end,
		AssignedIssues = function()
			return { viewer = { assignedIssues = page(linear.issues) } }
		end,
		Issues = function()
			return { issues = page(linear.issues) }
		end,
		IssueDescriptions = function(variables)
			local nodes = {}
			for _, id in variables.ids do
				local issue = found(id)
				if issue then
					table.insert(nodes, { id = issue.id, description = issue.description })
				end
			end
			return { issues = { nodes = nodes } }
		end,
		Issue = function(variables)
			return { issue = found(variables.id) }
		end,
		IssueUpdate = function(variables)
			local issue = found(variables.id)
			for _, state in STATES do
				if state.id == variables.input.stateId then
					issue.state = state
				end
			end
			issue.updatedAt = "2026-01-02T11:00:00.000Z"
			return { issueUpdate = { success = true, issue = issue } }
		end,
		Comment = function(variables)
			return { comment = linear.comments[variables.id] }
		end,
		CommentCreate = function(variables)
			linear.comments[variables.input.id] = variables.input
			return { commentCreate = { success = true, comment = { id = variables.input.id } } }
		end,
		CommentDelete = function(variables)
			linear.comments[variables.id] = nil
			return { commentDelete = { success = true } }
		end,
	}
	function linear.answer(call)
		local sent = json.decode(call.body)
		table.insert(linear.asked, { name = sent.operationName, variables = sent.variables })
		local failed = linear.fail and linear.fail(sent.operationName)
		if failed then
			return failed
		end
		local data = answers[sent.operationName](sent.variables)
		return { status = 200, headers = {}, body = json.encode({ data = data }) }
	end
	-- How many times `name` was asked.
	function linear.count(name)
		local n = 0
		for _, asked in linear.asked do
			n += if asked.name == name then 1 else 0
		end
		return n
	end
	return linear
end

-- Chat `c1`, linked to `reference`, whose events are added by `says`.
function world.chat(reference)
	local chat = { events = {}, seq = 0, per_page = 1000 }
	local function add(event)
		chat.seq += 1
		table.insert(chat.events, { seq = chat.seq, event = event })
		return chat.seq
	end
	chat.add = add
	-- A whole turn whose agent says `text`: the seq of its end.
	function chat.turn(text, outcome)
		add({ kind = "turn_started" })
		add({ kind = "text", delta = text })
		return add({ kind = "turn_ended", outcome = outcome or "completed" })
	end
	function chat.list()
		return { { id = "c1", project = "shop", title = "Fix the cart", external_ref = reference } }
	end
	function chat.read(call)
		local events, after = {}, call.after or 0
		for _, e in chat.events do
			if e.seq > after and #events < chat.per_page then
				table.insert(events, e)
			end
		end
		local last = if #events > 0 then events[#events].seq else after
		return { events = events, last = last, more = last < chat.seq }
	end
	return chat
end

-- Linear's MCP server, listing `tools` (each `{ name, description, inputSchema, annotations }`)
-- `per_page` at a time. `results` answers a tool's call by its name, given its arguments; `asked`
-- keeps each call as Nutria was asked it; `fail`, set by a test, raises Nutria's error words.
function world.mcp(tools)
	local mcp = { tools = tools, results = {}, asked = {}, per_page = 100, fail = nil }
	function mcp.answer(call)
		table.insert(mcp.asked, call)
		local failed = mcp.fail and mcp.fail(call)
		if failed then
			error(failed, 0)
		end
		if call.method == "tools/list" then
			local from = tonumber(call.params and call.params.cursor) or 1
			local page = {}
			for i = from, math.min(#mcp.tools, from + mcp.per_page - 1) do
				table.insert(page, mcp.tools[i])
			end
			local next_from = from + mcp.per_page
			return { tools = page, nextCursor = if next_from <= #mcp.tools then tostring(next_from) else nil }
		end
		local result = mcp.results[call.params.name]
		if not result then
			error(`mcp.linear.app: Unknown tool: {call.params.name}`, 0)
		end
		return result(call.params.arguments)
	end
	-- How many times `method` was asked.
	function mcp.count(method)
		local n = 0
		for _, asked in mcp.asked do
			n += if asked.method == method then 1 else 0
		end
		return n
	end
	return mcp
end

-- Linear's extension started by `t` against `linear`, `chat` and `mcp`, its key set unless
-- `secrets` says which are.
function world.start(t, linear, chat, storage, mcp, secrets)
	return t.start({
		storage = storage,
		secrets = secrets or { "token" },
		answers = {
			["http.request"] = linear and linear.answer,
			["chats.list"] = chat and chat.list,
			["chats.read"] = chat and chat.read,
			["mcp.call"] = mcp and mcp.answer,
		},
	})
end

return world
