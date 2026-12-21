local world = require("./_world")
return {
	["two windows retain independent filters after a reopen and the CLI searches the same fields"] = function(t)
		local linear = world.linear({ world.issue(1) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local shared = ext.published("linear/issue")
		local a = ext.run("filter", { values = { text = "map", state = "completed", project = "Atlas",
			milestone = "June", mine = "yes" } })
		local b = ext.run("filter", { values = { text = "trail", state = "triage" } })
		t.equal(ext.run("render", { window = a.window }), a.tree)
		local query = linear.asked[#linear.asked]
		t.equal(query.name, "AssignedIssues")
		t.equal(query.variables.filter, { title = { containsIgnoreCase = "map" }, state = { type = { eq = "completed" } },
			project = { name = { eqIgnoreCase = "Atlas" } }, projectMilestone = { name = { eqIgnoreCase = "June" } } })
		t.equal(ext.run("render", { window = b.window }), b.tree)
		t.equal(linear.asked[#linear.asked].variables.filter.state.type.eq, "triage")
		t.equal(ext.published("linear/issue"), shared)
		t.equal(ext.run("clear_filters", {}).tree, shared)
		t.equal(ext.run("search", { args = { state = "canceled" } }).nodes[1].identifier, "ENG-1")
		t.equal(linear.asked[#linear.asked].variables.filter.state.type.eq, "canceled")
	end,
}
