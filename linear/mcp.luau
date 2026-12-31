-- Linear's MCP server, reached from here with the key this machine keeps: its list of tools,
-- kept per account, and a call to one of them. Nutria puts the key into each request; the
-- extension never reads it.

local Account = require("./account")
local Words = require("./words")

local URL = "https://mcp.linear.app/mcp"

local AUTH = "Bearer {secret:token}"

-- How long a list read stays good: Linear adds and changes its tools without telling anyone.
local DAY = 24 * 60 * 60

-- A list past this many pages is cut there, so a server that keeps naming a next page can't
-- hold a run.
local MOST_PAGES = 20

-- Where an account's list is kept: `read_at` (seconds since the epoch) and `tools`, each with
-- its `name`, `description`, `inputSchema` and `readOnlyHint`.
local function key(account)
	return `mcp-tools/{account}`
end

local function index_key(account)
	return `mcp-index/{account}`
end

local function kept(account)
	return nutria.storage.get(key(account))
end

-- Why a request to Linear's MCP server failed, as an agent is told it. A refused key also
-- gets the item that needs you, as a refused write does.
local function failed(why)
	why = tostring(why)
	if string.find(why, "answered 401", 1, true) then
		Account.refused(Account.account(), nutria.secrets.set_at("token"))
		return Words.KEY_REFUSED
	end
	return why
end

-- Raises, with what the agent should do, when this machine has no key.
local function needs_key()
	if not nutria.secrets.set_at("token") then
		error(Words.NO_KEY, 0)
	end
end

-- Every page of `tools/list`, as the list keeps it.
local function read_list()
	local tools, cursor = {}, nil
	for _ = 1, MOST_PAGES do
		local result = nutria.mcp.call({
			url = URL,
			auth = AUTH,
			method = "tools/list",
			params = if cursor then { cursor = cursor } else nil,
		})
		local page = type(result) == "table" and result.tools
		for _, tool in (if type(page) == "table" then page else {}) do
			if type(tool) == "table" and type(tool.name) == "string" then
				local hints = type(tool.annotations) == "table" and tool.annotations or {}
				table.insert(tools, {
					name = tool.name,
					description = if type(tool.description) == "string" then tool.description else "",
					inputSchema = if type(tool.inputSchema) == "table" then tool.inputSchema else {},
					readOnlyHint = hints.readOnlyHint == true,
				})
			end
		end
		cursor = type(result) == "table" and type(result.nextCursor) == "string" and result.nextCursor
		if not cursor or cursor == "" then
			break
		end
	end
	return tools
end

local function index(account, listed)
	local names = {}
	for _, tool in listed.tools do
		names[tool.name] = tool.readOnlyHint == true
	end
	local small = { read_at = listed.read_at, names = names }
	nutria.storage.set(index_key(account), small)
	return small
end

-- The account's list: the one kept while it is under a day old, unless `again`; otherwise
-- read now. A read that fails keeps the old list, and gives why as well.
local function list(account, again)
	local old = kept(account)
	if old and not again and os.time() - (old.read_at or 0) < DAY then
		return old, nil
	end
	local read, tools = pcall(read_list)
	if not read then
		return old, failed(tools)
	end
	local new = { read_at = os.time(), tools = tools }
	nutria.storage.set(key(account), new)
	local small = index(account, new)
	return new, nil, small
end

-- Older installs have only the full list. Build the index once on upgrade.
local function lookup(account, name)
	local small = nutria.storage.get(index_key(account))
	if not small or os.time() - small.read_at >= DAY then
		local listed, why, fresh = list(account, false)
		if not listed then return nil, why end
		small = fresh or small or index(account, listed)
	end
	return small.names[name]
end

local function schema(account, name, again)
	needs_key()
	local listed, why = list(account, again)
	if not listed or (again and why) then error(why, 0) end
	for _, tool in listed.tools do
		if tool.name == name then return tool end
	end
	error(`Linear has no tool {name}: \`{nutria.cli()} ext guide linear\` lists them`, 0)
end

-- What an agent reads of a call's result: its text parts, and one line for each other part.
local function said(result)
	local lines = {}
	local content = type(result) == "table" and result.content
	for _, part in (if type(content) == "table" then content else {}) do
		if type(part) == "table" and part.type == "text" and type(part.text) == "string" then
			table.insert(lines, part.text)
		elseif type(part) == "table" then
			table.insert(lines, `[{tostring(part.type or "part")} omitted]`)
		end
	end
	return table.concat(lines, "\n")
end

-- Calls `name` with `arguments` for `account`: what it says, or an error with it.
local function call(account, name, arguments)
	needs_key()
	local hint, why = lookup(account, name)
	if why then error(why, 0) end
	if hint == nil then
		schema(account, name, true)
	end
	local sent, result = pcall(nutria.mcp.call, {
		url = URL,
		auth = AUTH,
		method = "tools/call",
		params = { name = name, arguments = arguments or {} },
	})
	if not sent then
		error(failed(result), 0)
	end
	local text = said(result)
	if type(result) == "table" and result.isError then
		error(if text ~= "" then text else `Linear's {name} failed`, 0)
	end
	return text
end

return {
	list = list,
	lookup = lookup,
	schema = schema,
	call = call,
}
