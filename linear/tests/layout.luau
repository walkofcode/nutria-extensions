local world = require("./_world")

local function child(tree, key)
	for _, node in tree.children do
		if node.key == key then return node end
	end
	error(`Missing {key}`)
end

local function choose(ext, tree, key, window)
	local action = child(child(tree, "browse"), key).action
	return ext.run(action.handler, { args = action.args, window = window })
end

return {
	["the installation remembers the layout and keeps all row actions"] = function(t)
		local linear = world.linear({ world.issue(1), world.issue(2) })
		local ext = world.start(t, linear)
		ext.run("sync_now", {})
		local board = ext.published("linear/issue")
		t.equal(child(board, "board").board, true)
		t.equal(child(child(board, "browse"), "columns").icon, "check")
		choose(ext, board, "stacked")
		local list = ext.published("linear/issue")
		t.equal(child(list, "board").board, false)
		t.equal(child(list, "board").children, child(board, "board").children)
		t.equal(child(child(list, "browse"), "stacked").icon, "check")
		local reopened = world.start(t, linear, ext.storage())
		reopened.run("sync_now", {})
		t.equal(child(reopened.published("linear/issue"), "board").board, false)
		choose(reopened, list, "columns")
		t.equal(child(reopened.published("linear/issue"), "board").board, true)
	end,
	["switching a filtered page keeps the filters and issue actions"] = function(t)
		local linear = world.linear({ world.issue(1), world.issue(2, {
			state = { id = "review", name = "Review", type = "started" },
		}) })
		local ext = world.start(t, linear)
		ext.run("sync_now", {})
		local page = ext.run("filter", { values = { text = "map", project = "Orbit" }, args = { after = "second" } })
		local list = choose(ext, page.tree, "stacked", page.window)
		t.equal(list.window, page.window)
		t.equal(child(list.tree, "filters"), child(page.tree, "filters"))
		t.equal(child(list.tree, "board").board, false)
		t.equal(child(list.tree, "board").children, child(page.tree, "board").children)
		t.equal(linear.asked[#linear.asked].variables.after, "second")
		t.equal(choose(ext, list.tree, "columns", list.window).tree, page.tree)
	end,
}
