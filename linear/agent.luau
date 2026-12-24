-- What agents reach through Nutria: one tool, `mcp`, that passes a call to a tool of Linear's
-- MCP server; whether a call reads or writes, for a chat in Manual; and the list of Linear's
-- tools that follows `agent.md` in the guide.

local json = require("./json")
local Mcp = require("./mcp")
local Text = require("./text")

local first_chars = Text.first_chars

-- What the guide gives of a tool's description: its first lines, each cut to a length.
local DESCRIPTION_LINES = 2

local DESCRIPTION_LINE_CHARS = 160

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
local function reads(tool)
	return tool ~= nil and tool.readOnlyHint == true
end

function handlers.classify_mcp(input)
	local account = account_of(input)
	local listed = Mcp.kept(account)
	-- With no list yet, one is read, so that a chat's first read in Manual isn't asked for.
	if not listed and nutria.secrets.set_at("token") then
		listed = Mcp.list(account, true)
	end
	local call = call_args(input)
	if reads(Mcp.find(listed, call.tool)) then
		return "read"
	end
	-- Only describe the whole change. If it edits other fields too, show them all.
	local args = call.args
	if call.tool == "save_issue" and type(args) == "table"
		and type(args.id) == "string" and args.id ~= ""
		and type(args.state) == "string" and args.state ~= "" then
		for key in args do
			if key ~= "id" and key ~= "state" then
				return "write"
			end
		end
		return { wording = {
			en = `change {args.id} to {args.state}`,
			es = `cambiar {args.id} a {args.state}`,
		} }
	end
	return "write"
end

-- What an argument of `schema` is, in the guide's words.
local function kind(schema)
	local named = type(schema) == "table" and schema.type
	if type(named) == "table" then
		for _, one in named do
			if one ~= "null" then
				named = one
				break
			end
		end
	end
	if named == "string" then
		return "text", "…"
	elseif named == "number" or named == "integer" then
		return "number", 1
	elseif named == "boolean" then
		return "true or false", true
	elseif named == "array" then
		return "list", { "…" }
	elseif named == "object" then
		return "object", {}
	end
	return "anything", "…"
end

-- A tool's arguments, the required ones first: `name (kind, required)` each; and an example
-- of its arguments, with the required ones.
local function arguments(tool)
	local schema = tool.inputSchema or {}
	local properties = type(schema.properties) == "table" and schema.properties or {}
	local required = {}
	for _, name in (type(schema.required) == "table" and schema.required or {}) do
		required[name] = true
	end
	local names = {}
	for name in properties do
		table.insert(names, name)
	end
	table.sort(names, function(a, b)
		if (required[a] == true) ~= (required[b] == true) then
			return required[a] == true
		end
		return a < b
	end)
	local listed, example = {}, {}
	for _, name in names do
		local what, sample = kind(properties[name])
		local need = if required[name] then "required" else "optional"
		table.insert(listed, `\`{name}\` ({what}, {need})`)
		if required[name] then
			example[name] = sample
		end
	end
	return listed, example
end

-- A tool's description as the guide gives it.
local function description(tool)
	local lines = {}
	for line in string.gmatch(tool.description or "", "[^\n]+") do
		line = Text.trimmed(line)
		if line ~= "" then
			table.insert(lines, first_chars(line, DESCRIPTION_LINE_CHARS))
		end
		if #lines == DESCRIPTION_LINES then
			break
		end
	end
	return table.concat(lines, "\n")
end

-- `cli`: the command of the installation the agent works in.
local function block(tool, cli)
	local listed, example = arguments(tool)
	local call = json.encode({ tool = tool.name, args = example })
	local out = {
		`### {tool.name} ({if reads(tool) then "reads" else "writes"})`,
		"",
	}
	local said = description(tool)
	if said ~= "" then
		table.insert(out, said)
		table.insert(out, "")
	end
	table.insert(out, "Arguments: " .. (if #listed > 0 then table.concat(listed, ", ") else "none"))
	table.insert(out, "")
	table.insert(out, `    {cli} ext call linear/mcp --args '{call}'`)
	return table.concat(out, "\n")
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
	local cli = nutria.cli()
	for _, tool in tools do
		table.insert(out, "")
		table.insert(out, block(tool, cli))
	end
	return table.concat(out, "\n")
end

return handlers
