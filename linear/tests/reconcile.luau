local world = require("./_world")
local json = require("../json")
local tests = {}

tests["retry a dropped team read but bound repeated failures"] = function(t)
	for _, status in { 500, 400 } do
		local linear = world.linear({})
		local ext = world.start(t, linear)
		linear.fail = function(op)
			return op == "Teams" and { status = status, headers = {}, body = "" } or nil
		end
		for _ = 1, 9 do
			ext.run("sync", {})
		end
		t.equal(linear.count("Teams"), if status == 500 then 5 else 1)
	end
end

tests["a single missed team read recovers next tick"] = function(t)
	local linear = world.linear({})
	local ext = world.start(t, linear)
	linear.fail = function(op)
		return op == "Teams" and { status = 503, headers = {}, body = "" } or nil
	end
	ext.run("sync", {})
	linear.fail = nil
	ext.run("sync", {})
	t.equal(ext.storage().teams, { "t-eng" })
end

tests["hidden and archived issues disappear at reconciliation"] = function(t)
	local linear = world.linear({ world.issue(1), world.issue(2) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	linear.issues = { world.issue(1, { archivedAt = "today" }) }
	for _ = 1, 31 do
		ext.run("sync", {})
	end
	t.equal(ext.storage()["issue/i-1"], nil)
	t.equal(ext.storage()["issue/i-2"], nil)
end

tests["a rename behind six hundred other changes arrives within two syncs"] = function(t)
	local linear = world.linear({ world.issue(1) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	linear.issues = { world.issue(1, { title = "Renamed", updatedAt = "2026-02-01T00:00:00Z" }) }
	linear.fail = function(op)
		if op == "Issues" then
			local nodes = {}
			local offset = (linear.count(op) - 1) * 50
			for i = 1, 50 do
				table.insert(nodes, world.issue(602 - offset - i, { assignee = { id = "other" } }))
			end
			return { status = 200, headers = {}, body = json.encode({ data = {
				issues = { nodes = nodes, pageInfo = { hasNextPage = offset < 600 } },
			} }) }
		end
	end
	ext.run("sync", {})
	ext.run("sync", {})
	t.equal(ext.storage()["issue/i-1"].title, "Renamed")
end

tests["a team formerly capped at five hundred recovers its older issue when it shrinks"] = function(t)
	local old = world.issue(1, { assignee = { id = "other" } })
	local linear = world.linear({ old })
	local saved = {
		account = { id = "u-1", name = "Sam Example", teams = "ENG" },
		cursor = "2026-01-03T00:00:00Z",
		passes = 29,
		cut_teams = { ENG = true },
	}
	for n = 2, 501 do
		saved[`issue/i-{n}`] = { id = `i-{n}`, team = "ENG", updated = saved.cursor }
	end
	local ext = t.start({ storage = saved, settings = { teams = "ENG" }, secrets = { "token" },
		answers = { ["http.request"] = linear.answer } })
	ext.run("sync", {})
	local result = ext.storage()
	t.equal(result["issue/i-1"].identifier, "ENG-1")
	t.equal(result["issue/i-501"], nil)
	t.equal(result.cut_teams, nil)
end

return tests
