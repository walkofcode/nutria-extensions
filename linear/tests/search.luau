local world = require("./_world")
return {
	["a shared render stays absent and a long project list says where it ends"] = function(t)
		local saved = { account = { name = "Sam", id = "viewer" } }
		for n = 1, 51 do saved[`issue/{n}`] = { project = `Project {n}` } end
		local linear = world.linear({})
		local ext = world.start(t, linear, saved)
		t.equal(ext.run("render", {}), nil)
		local form = ext.run("filter", { values = {} }).tree.children[1]
		t.equal(#form.children[1].children[1].input.options, 51)
		t.contains(form.children[3].title.en, "50 synced names")
	end,
	["project selection limits milestones and clearing resets the count"] = function(t)
		local linear = world.linear({
			world.issue(1, { project = { name = "Atlas" }, projectMilestone = { name = "Preview" } }),
			world.issue(2, { project = { name = "Orbit" }, projectMilestone = { name = "Launch" } }),
		})
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local answer = ext.run("filter", { values = { project = "Orbit", milestone = "-" } })
		local fields = answer.tree.children[1].children[1].children
		t.equal(#fields[1].input.options, 3)
		t.equal(#fields[2].input.options, 2)
		t.equal(fields[2].input.options[2].title, "Launch")
		t.equal(answer.tree.children[2].children[1].text.es, "2 resultados")
		t.equal(answer.tree.children[2].children[1].text.en, "2 results")
		t.equal(answer.tree.children[2].children[2].action.handler, "clear_filters")
		t.equal(ext.run("clear_filters", {}).window, {})
	end,
	["two windows retain independent filters after a reopen and the CLI searches the same fields"] = function(t)
		local linear = world.linear({ world.issue(1) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local shared = ext.published("linear/issue")
		local a = ext.run("filter", { values = { text = "map", state = "completed", project = "Atlas",
			milestone = "June", mine = "yes" } })
		t.equal(a.tree.children[4].board, true)
		t.equal(a.tree.children[4].children[1].children[1].title, "ENG-1 · Example issue 1")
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
