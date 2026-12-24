-- What agents reach through Nutria: `linear/mcp`, which passes a call to Linear's MCP server,
-- its classify for Manual, and the list of tools in the guide.

local world = require("./_world")

local tests = {}

local function text(said)
	return { content = { { type = "text", text = said } } }
end

-- Linear's MCP server with a tool that reads and one that writes.
local function server()
	local mcp = world.mcp({
		{
			name = "get_issue",
			description = "Reads an issue.\nWith its comments.\nAnd its history.",
			inputSchema = {
				type = "object",
				properties = { id = { type = "string" }, comments = { type = "boolean" } },
				required = { "id" },
			},
			annotations = { readOnlyHint = true },
		},
		{
			name = "save_comment",
			description = "Writes a comment.",
			inputSchema = {
				type = "object",
				properties = { issueId = { type = "string" }, body = { type = "string" } },
				required = { "issueId", "body" },
			},
		},
	})
	mcp.results.get_issue = function(arguments)
		return {
			content = {
				{ type = "text", text = `{arguments.id} · Example issue` },
				{ type = "image", data = "AAAA", mimeType = "image/png" },
			},
		}
	end
	return mcp
end

local function call(tool, args)
	return { args = { tool = tool, args = args }, account = "default", chat = "c1" }
end

tests["a read passes through with the key, and its text comes back"] = function(t)
	local mcp = server()
	local ext = world.start(t, nil, nil, mcp)
	t.equal(ext.run("tool_mcp", call("get_issue", { id = "ENG-1" })), "ENG-1 · Example issue\n[image omitted]")
	local sent = mcp.asked[#mcp.asked]
	t.equal(sent.method, "tools/call")
	t.equal(sent.url, "https://mcp.linear.app/mcp")
	t.equal(sent.auth, "Bearer {secret:token}")
	t.equal(sent.params, { name = "get_issue", arguments = { id = "ENG-1" } })
	ext.run("tool_mcp", call("get_issue", { id = "ENG-2" }))
	t.equal(mcp.count("tools/list"), 1)
end

tests["a tool's error is raised with its words"] = function(t)
	local mcp = server()
	mcp.results.save_comment = function()
		return { isError = true, content = { { type = "text", text = "Issue not found" } } }
	end
	local ext = world.start(t, nil, nil, mcp)
	t.contains(t.fails(ext.run, "tool_mcp", call("save_comment", { issueId = "x", body = "Hi" })), "Issue not found")
end

tests["an unknown name reads the list once more, then says how to list them"] = function(t)
	local mcp = server()
	local ext = world.start(t, nil, nil, mcp)
	ext.run("tool_mcp", call("get_issue", { id = "ENG-1" }))
	local said = t.fails(ext.run, "tool_mcp", call("delete_everything"))
	t.contains(said, "Linear has no tool delete_everything: `nutria-test ext guide linear` lists them")
	t.equal(mcp.count("tools/list"), 2)
	t.equal(mcp.count("tools/call"), 1)
end

tests["a tool Linear added since the list was read is found by reading it again"] = function(t)
	local mcp = server()
	local ext = world.start(t, nil, nil, mcp)
	ext.run("tool_mcp", call("get_issue", { id = "ENG-1" }))
	table.insert(mcp.tools, { name = "list_teams", inputSchema = {} })
	mcp.results.list_teams = function()
		return text("ENG")
	end
	t.equal(ext.run("tool_mcp", call("list_teams")), "ENG")
	t.equal(mcp.asked[#mcp.asked].params, { name = "list_teams", arguments = {} })
end

tests["every page of the list is kept, and a list a day old is read again"] = function(t)
	local mcp = server()
	mcp.per_page = 1
	local storage = {}
	local ext = world.start(t, nil, storage, mcp)
	ext.run("tool_mcp", call("get_issue", { id = "ENG-1" }))
	local kept = ext.storage()["mcp-tools/default"]
	t.equal(#kept.tools, 2)
	t.equal(mcp.count("tools/list"), 2)
	kept.read_at -= 24 * 60 * 60
	local again = world.start(t, nil, { ["mcp-tools/default"] = kept }, mcp)
	again.run("tool_mcp", call("get_issue", { id = "ENG-1" }))
	t.equal(mcp.count("tools/list"), 4)
end

tests["a list that can't be read again keeps the old one"] = function(t)
	local mcp = server()
	local old = { read_at = os.time() - 2 * 24 * 60 * 60, tools = { { name = "get_issue", readOnlyHint = true } } }
	mcp.fail = function(asked)
		return if asked.method == "tools/list" then "mcp.linear.app did not answer in time" else nil
	end
	local ext = world.start(t, nil, { ["mcp-tools/default"] = old }, mcp)
	t.equal(ext.run("tool_mcp", call("get_issue", { id = "ENG-1" })), "ENG-1 · Example issue\n[image omitted]")
	t.equal(ext.storage()["mcp-tools/default"], old)
	t.equal(ext.run("classify_mcp", call("get_issue")), "read")
end

tests["a state change names the issue and state without hiding other changes"] = function(t)
	local ext = world.start(t, nil, nil, server())
	local args = { id = "ENG-42", state = "Done" }
	t.equal(ext.run("classify_mcp", call("save_issue", args)), {
		wording = { en = "change ENG-42 to Done", es = "cambiar ENG-42 a Done" },
	})
	args.title = "New title"
	t.equal(ext.run("classify_mcp", call("save_issue", args)), "write")
end

tests["a call reads only for a tool Linear marks read-only"] = function(t)
	local mcp = server()
	local ext = world.start(t, nil, nil, mcp)
	t.equal(ext.run("classify_mcp", call("get_issue", { id = "ENG-1" })), "read")
	t.equal(mcp.count("tools/list"), 1)
	t.equal(ext.run("classify_mcp", call("save_comment")), "write")
	t.equal(ext.run("classify_mcp", call("delete_everything")), "write")
	t.equal(ext.run("classify_mcp", { args = {}, account = "default" }), "write")
	t.equal(mcp.count("tools/list"), 1)
	t.equal(mcp.count("tools/call"), 0)
end

tests["with no list, every call counts as a write"] = function(t)
	local mcp = server()
	mcp.fail = function()
		return "mcp.linear.app answered 503"
	end
	local ext = world.start(t, nil, nil, mcp)
	t.equal(ext.run("classify_mcp", call("get_issue")), "write")
	local keyless = world.start(t, nil, nil, server(), {})
	t.equal(keyless.run("classify_mcp", call("get_issue")), "write")
	t.equal(#keyless.calls("mcp.call"), 0)
end

tests["the guide lists each tool with its arguments, whether it writes, and a call"] = function(t)
	local ext = world.start(t, nil, nil, server())
	local guide = ext.run("agent_guide", { account = "default" })
	t.contains(guide, "## Linear's tools")
	t.contains(guide, "### get_issue (reads)\n\nReads an issue.\nWith its comments.\n\n")
	t.equal(string.find(guide, "And its history", 1, true), nil)
	t.contains(guide, "Arguments: `id` (text, required), `comments` (true or false, optional)")
	t.contains(guide, `nutria-test ext call linear/mcp --args '\{"args":\{"id":"…"},"tool":"get_issue"}'`)
	t.contains(guide, "### save_comment (writes)")
	t.contains(guide, "Arguments: `body` (text, required), `issueId` (text, required)")
	t.equal(ext.run("agent_guide", { account = "default" }), guide)
	t.equal(#ext.calls("mcp.call"), 1)
end

tests["a key Linear refuses is reported, to the agent and to you"] = function(t)
	local mcp = server()
	mcp.fail = function()
		return "mcp.linear.app answered 401"
	end
	local ext = world.start(t, nil, nil, mcp)
	t.contains(t.fails(ext.run, "tool_mcp", call("get_issue", { id = "ENG-1" })), "Linear refused the key")
	t.equal(#ext.calls("needs_you.add"), 1)
	t.contains(ext.run("agent_guide", { account = "default" }), "Linear refused the key")
end

tests["with no key, the agent is told how to add one"] = function(t)
	local ext = world.start(t, nil, nil, server(), {})
	t.contains(t.fails(ext.run, "tool_mcp", call("get_issue", { id = "ENG-1" })), "No Linear key")
	t.contains(ext.run("agent_guide", { account = "default" }), "no Linear key")
	t.equal(#ext.calls("mcp.call"), 0)
end

return tests
