local world = require("./_world")
return {
	["long descriptions cannot be replaced by a preview"] = function(t)
		local linear = world.linear({ world.issue(1, { description = string.rep("x", 8200) }) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local form = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1]
		t.equal(form.submit.args.was.description, nil)
		t.equal(form.children[3].action.url, linear.issues[1].url)
	end,
	["save only changed fields and reject invalid estimates"] = function(t)
		local linear = world.linear({ world.issue(1, { description = "Keep", estimate = 1 }) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local args = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1].submit.args
		local input = { args = args, values = { estimate = "bad" } }
		t.contains(ext.run("save_fields", input).notice, "whole number")
		linear.asked = {}
		input.values = { title = "Test", estimate = "3", description = "Keep", addedLabelIds = "label",
			dueDate = "2027-01-02", projectId = "p", cycleId = "c" }
		t.equal(ext.run("save_fields", input).notice, "Saved fields")
		t.equal(linear.asked[1].variables.input, { title = "Test", estimate = 3, addedLabelIds = { "label" },
			dueDate = "2027-01-02", projectId = "p", cycleId = "c" })
		input.values = { projectMilestoneId = "m", description = "New" }
		linear.asked = {}
		ext.run("save_fields", input)
		t.equal(linear.asked[1].variables.input, { projectMilestoneId = "m", description = "New" })
	end,
	["who is signed in stays in both languages after a change"] = function(t)
		local linear = world.linear({ world.issue(1) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local args = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1].submit.args
		t.equal(ext.run("save_fields", { args = args, values = { title = "Test" } }).notice, "Saved fields")
		local says = ext.published("linear/issue").children[1].title
		t.equal(says, { en = "Signed in as Sam Example", es = "Sesión iniciada como Sam Example" })
	end,
}
