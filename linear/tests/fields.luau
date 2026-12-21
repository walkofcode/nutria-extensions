local world = require("./_world")
return {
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
}
