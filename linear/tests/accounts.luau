-- Accounts: what a key reaches, the teams to choose from, and two workspaces side by side.

local world = require("./_world")

-- The keys of the issues the list shows now.
local function rows(ext)
	local keys = {}
	for _, child in ext.published("linear/issue").children do
		for _, group in (child.board and child.children or {}) do
			for _, row in group.children or {} do
				table.insert(keys, row.key)
			end
		end
	end
	return keys
end

local function answering(status, code)
	return function()
		local body = if code then `\{"errors":[\{"extensions":\{"code":"{code}"}}]}` else "{}"
		return { status = status, headers = {}, body = body }
	end
end

local tests = {}

tests["a key that works says its workspace, person and teams"] = function(t)
	local linear = world.linear({})
	local ext = world.start(t, linear)
	local said = ext.run("check_account", { account = "default" })
	t.equal(said.connected.en, "Connected to Example Works as Sam Example, 2 teams")
	t.equal(said.connected.es, "Conectado a Example Works como Sam Example, 2 equipos")
	linear.teams = { linear.teams[1] }
	said = ext.run("check_account", { account = "default" })
	t.equal(said.connected.en, "Connected to Example Works as Sam Example, 1 team")
end

tests["a key Linear refuses says so, and one it can't check is an error"] = function(t)
	local linear = world.linear({})
	local ext = world.start(t, linear)
	linear.fail = answering(400, "AUTHENTICATION_ERROR")
	t.contains(ext.run("check_account", {}).refused.en, "doesn't accept this key")
	linear.fail = answering(500)
	t.contains(t.fails(ext.run, "check_account", {}), "Linear can't be reached")
	linear.fail = answering(429)
	t.contains(t.fails(ext.run, "check_account", {}), "asks to wait")
	t.equal(#ext.calls("needs_you.add"), 0, "a check says it where the key was set")
end

tests["the teams to choose from are named and in order"] = function(t)
	local ext = world.start(t, world.linear({}))
	t.equal(ext.run("team_choices", { account = "default", setting = "teams" }), {
		{ value = "ENG", label = "Engineering (ENG)" },
		{ value = "OPS", label = "Operations (OPS)" },
	})
end

tests["two workspaces sync apart, each with its own issues and list"] = function(t)
	local linear = world.linear({ world.issue(1), world.issue(2) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	t.equal(rows(ext), { "ENG-2", "ENG-1" })

	ext.account("home", "Home")
	linear.issues = { world.issue(7) }
	ext.run("sync", {})
	t.equal(rows(ext), { "ENG-7" })
	t.equal(ext.storage()["issue/i-1"], nil)

	ext.account("default")
	linear.issues = { world.issue(1), world.issue(2), world.issue(3) }
	ext.run("sync", {})
	t.equal(rows(ext), { "ENG-3", "ENG-2", "ENG-1" })
	ext.account("home")
	t.equal(rows(ext), { "ENG-7" })
end

tests["a refused key's item names the account it is of"] = function(t)
	local linear = world.linear({})
	linear.fail = answering(401)
	local ext = world.start(t, linear)
	ext.run("sync", {})
	ext.account("home", "Home")
	ext.run("sync", {})
	local items = ext.calls("needs_you.add")
	t.equal(#items, 2, "one for each")
	t.contains(t.json(items[1]), "Linear refused the key:")
	t.contains(t.json(items[2]), "Linear refused the key of Home:")
end

return tests
