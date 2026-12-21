-- Changing an issue from its detail.

local world = require("./_world")

local tests = {}

-- The extension, once synced with one issue.
local function synced(t, with)
	local linear = world.linear({ world.issue(1, with) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	linear.asked = {}
	return ext, linear
end

local function node(tree, key)
	for _, child in tree.children do
		if child.key == key then
			return child
		end
	end
	return nil
end

tests["a change sends only what was changed, and can be undone"] = function(t)
	local ext, linear = synced(t)
	local form = node(ext.run("open", { args = { issue = "i-1" } }).tree, "change")
	linear.asked = {}
	local answer = ext.run("edit", {
		args = form.submit.args,
		values = { state = "s-doing", assignee = "u-1", priority = "3" },
	})
	t.equal(linear.asked[1].variables.input, { stateId = "s-doing" })
	t.equal(node(answer.tree, "changed").title.es, "Cambios: Estado Todo → In progress")
	t.equal(node(answer.tree, "changed").title.en, "Changed: State Todo → In progress")
	local undo = node(answer.tree, "undo").action.args
	t.contains(ext.run("undo_edit", { args = undo }).notice, "Undone: State In progress → Todo")
	t.equal(linear.issues[1].state.name, "Todo")
end

tests["an undo leaves what was changed in Linear since"] = function(t)
	local ext, linear = synced(t)
	local form = node(ext.run("open", { args = { issue = "i-1" } }).tree, "change")
	linear.asked = {}
	local answer = ext.run("edit", { args = form.submit.args, values = { state = "s-doing" } })
	linear.issues[1].state = { id = "s-done", name = "Done", type = "completed", position = 4 }
	local undo = node(answer.tree, "undo").action.args
	t.contains(ext.run("undo_edit", { args = undo }).notice, "nothing was undone")
	t.equal(linear.count("IssueUpdate"), 1)
end

return tests
