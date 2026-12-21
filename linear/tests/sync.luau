-- The sync: what it reads, what it keeps, and what it says when Linear can't be read.

local world = require("./_world")

local DONE = { id = "s-done", name = "Done", type = "completed", position = 4 }
local OPS = { key = "OPS" }

-- What the list says, its sections' rows by their keys.
local function listed(ext)
	local tree, rows = ext.published("linear/issue"), {}
	local groups = {}
	for _, child in tree.children do
		if child.board then groups = child.children end
	end
	for _, node in groups do
		if node.t ~= "section" then continue end
		for _, row in node.children or {} do
			table.insert(rows, row.key)
		end
	end
	return rows, tree.children[1].title
end

local tests = {}

tests["the open issues assigned to you are listed, newest first"] = function(t)
	local linear = world.linear({ world.issue(1), world.issue(2) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	local rows, says = listed(ext)
	t.equal(rows, { "ENG-2", "ENG-1" })
	t.equal(says.es, "Sesión iniciada como Sam Example")
	t.equal(says.en, "Signed in as Sam Example")
	t.equal(ext.storage()["cursor"], "2026-01-02T10:00:02.000Z")
end

tests["a later sync asks for what changed since, and drops what was closed"] = function(t)
	local linear = world.linear({ world.issue(1), world.issue(2) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	linear.issues = { world.issue(1, { state = DONE, updatedAt = "2026-01-02T12:00:00.000Z" }) }
	linear.asked = {}
	ext.run("sync", {})
	t.equal(listed(ext), { "ENG-2" })
	t.equal(linear.asked[1].name, "Issues")
	t.equal(linear.asked[1].variables.filter.updatedAt.gt, "2026-01-02T10:00:02.000Z")
end

tests["the issues of the teams named are listed too, and no other's"] = function(t)
	local theirs = { id = "u-2", name = "Alex Example" }
	local linear = world.linear({
		world.issue(1, { assignee = theirs, team = OPS }),
		world.issue(2, { assignee = theirs }),
	})
	local ext = t.start({
		settings = { teams = "ops, web" },
		secrets = { "token" },
		answers = { ["http.request"] = linear.answer },
	})
	ext.run("sync", {})
	t.equal(listed(ext), { "ENG-1" })
	local said = ext.published("linear/issue").children
	t.equal(said[3].title.en, "OPS: Linear has no team OPS this key can see")
end

tests["without a key it says how to make one, and asks Linear nothing"] = function(t)
	local linear = world.linear({})
	local ext = t.start({ answers = { ["http.request"] = linear.answer } })
	ext.run("sync", {})
	local _, says = listed(ext)
	t.contains(says.es, "Falta la clave")
	t.contains(says.en, "No Linear key")
	t.equal(linear.asked, {})
end

tests["a key Linear refuses needs you once and is not sent again"] = function(t)
	local linear = world.linear({})
	linear.fail = function()
		return { status = 401, headers = {}, body = "" }
	end
	local ext = world.start(t, linear)
	ext.run("sync", {})
	ext.run("sync", {})
	t.equal(#linear.asked, 1)
	t.equal(#ext.calls("needs_you.add"), 1)
end

tests["another key refused needs you again, whatever became of the last one"] = function(t)
	local linear = world.linear({})
	linear.fail = function()
		return { status = 401, headers = {}, body = "" }
	end
	-- The last key refused was set at 1, and its item may be done or skipped by now.
	local ext = world.start(t, linear, { account = { refused = 1, item = "last" } })
	ext.run("sync", {})
	t.equal(#ext.calls("needs_you.done"), 1)
	t.equal(#ext.calls("needs_you.add"), 1)
	ext.run("sync", {})
	t.equal(#ext.calls("needs_you.add"), 1)
end

tests["rate limited, it waits until Linear says"] = function(t)
	local linear = world.linear({ world.issue(1) })
	local ext = world.start(t, linear)
	linear.fail = function(name)
		return name == "AssignedIssues"
			and { status = 429, headers = { ["retry-after"] = "600" }, body = "" }
	end
	ext.run("sync", {})
	local asked = #linear.asked
	linear.fail = nil
	ext.run("sync", {})
	t.equal(#linear.asked, asked, "nothing is asked while it waits")
	t.ok(ext.storage()["wait"] > os.time() + 500)
end

return tests
