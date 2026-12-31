-- What agents reach through Nutria: a tool, `mcp`, that passes a call to a tool of Linear's
-- MCP server; whether a call reads or writes, for a chat in Manual; and the list of Linear's
-- tools that follows `agent.md` in the guide.

local json = require("./json")
local Mcp = require("./mcp")
local handlers = {}

local function account_of(input)
	return if type(input.account) == "string" then input.account else "default"
end

local function call_args(input)
	return if type(input.args) == "table" then input.args else {}
end

-- `linear/mcp`: `args.tool` called with `args.args`, its text answered.
function handlers.tool_mcp(input)
	local args = call_args(input)
	return Mcp.call(account_of(input), args.tool, args.args)
end

-- Reads only when Linear marks its tool read-only. A missing mark (MCP's default is a write),
-- a tool not listed or no list at all count as a write, so Manual asks rather than not.
function handlers.classify_mcp(input)
	local call = call_args(input)
	if nutria.secrets.set_at("token") and Mcp.lookup(account_of(input), call.tool) == true then
		return "read"
	end
	-- Never hide extra fields behind a short state-change approval.
	local args = call.args
	if call.tool == "UpdateIssue" and type(args) == "table" then
		for key in args do
			if key ~= "issue" and key ~= "state" then return "write" end
		end
		local function only(value, key)
			if type(value) == "string" and value ~= "" then return value end
			if type(value) ~= "table" then return nil end
			for k in value do
				if k ~= key then return nil end
			end
			if type(value[key]) == "string" and value[key] ~= "" then return value[key] end
			return nil
		end
		local issue, state = only(args.issue, "id"), only(args.state, "name")
		if issue and state then
			return { wording = {
				en = `change {issue} to {state}`,
				es = `cambiar {issue} a {state}`,
			} }
		end
	end
	return "write"
end

function handlers.tool_schema(input)
	return json.encode(Mcp.schema(account_of(input), call_args(input).tool))
end

-- The guide's second part: the tools Linear lists now, read again once a day.
function handlers.agent_guide(input)
	if not nutria.secrets.set_at("token") then
		return "## Linear's tools\n\nThere is no Linear key on this machine yet, so its tools can't be listed."
	end
	local listed, why = Mcp.list(account_of(input), false)
	if not listed then
		return `## Linear's tools\n\nLinear's tools can't be listed now: {why}`
	end
	-- What storage gives is read-only, so it is sorted as a copy.
	local tools = {}
	for _, tool in listed.tools do
		table.insert(tools, tool)
	end
	table.sort(tools, function(a, b)
		return a.name < b.name
	end)
	local out = { "## Linear's tools", "", os.date("!As Linear listed them on %Y-%m-%d.", listed.read_at) }
	for _, tool in tools do
		local fields = tool.inputSchema and tool.inputSchema.properties
		if tool.readOnlyHint and type(fields) == "table" and fields.entities and fields.selectByType then
			local call = json.encode({ tool = tool.name, args = {
				entities = { { type = "Issue", id = "ENG-42" } },
				selectByType = { Issue = { description = true, comments = true } },
			} })
			table.insert(out, "\nRead an issue and its comments (replace ENG-42)\n")
			table.insert(out, `    {nutria.cli()} ext call linear/mcp --args '{call}'`)
			break
		end
	end
	-- The host cuts guide_run at 32 KiB of characters. Keep the schemas on demand.
	table.insert(out, "\nRequired arguments follow each name.\n")
	for _, tool in tools do
		local required = tool.inputSchema and tool.inputSchema.required
		local names = if type(required) == "table" then table.concat(required, ", ") else ""
		local suffix = if names == "" then "" else "  " .. names
		table.insert(out, `- {tool.name} ({if tool.readOnlyHint then "reads" else "writes"}){suffix}`)
	end
	return table.concat(out, "\n")
end

return handlers
