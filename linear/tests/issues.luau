-- Changing an issue from its detail, and the ticks of New chat and Close chat.

local world = require("./_world")

local tests = {}

-- The extension, once synced with one issue.
local function synced(t, with)
	local linear = world.linear({ world.issue(1, with) })
	local ext = world.start(t, linear, world.chat("linear:ENG-1"))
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
	local answer = ext.run("edit", {
		args = form.submit.args,
		values = { state = "s-doing", assignee = "u-1", priority = "3" },
	})
	t.equal(linear.asked[1].variables.input, { stateId = "s-doing" })
	t.equal(node(answer.tree, "changed").title, "Changed: State Todo → In progress")
	local undo = node(answer.tree, "undo").action.args
	t.contains(ext.run("undo_edit", { args = undo }).notice, "Undone: State In progress → Todo")
	t.equal(linear.issues[1].state.name, "Todo")
end

tests["an undo leaves what was changed in Linear since"] = function(t)
	local ext, linear = synced(t)
	local form = node(ext.run("open", { args = { issue = "i-1" } }).tree, "change")
	local answer = ext.run("edit", { args = form.submit.args, values = { state = "s-doing" } })
	linear.issues[1].state = { id = "s-done", name = "Done", type = "completed", position = 4 }
	local undo = node(answer.tree, "undo").action.args
	t.contains(ext.run("undo_edit", { args = undo }).notice, "nothing was undone")
	t.equal(linear.count("IssueUpdate"), 1)
end

tests["starting a chat moves its issue to the first started state, once"] = function(t)
	local ext = synced(t)
	local input = { reference = "linear:ENG-1", chat = { id = "c1" } }
	t.equal(ext.run("start_work", input).notice, "Moved ENG-1 to In progress")
	t.contains(ext.run("start_work", input).notice, "already In progress")
	t.equal(ext.run("mark_done", input).notice, "Moved ENG-1 to Done")
end

tests["a chat made for an issue gets its card and its panel"] = function(t)
	local ext = synced(t)
	ext.run("on_chat_created", { event = "chat.created", chat = "c1" })
	t.equal(ext.published("linear/issue", { chat = "c1" }).title, "ENG-1 · Example issue 1")
	t.equal(ext.calls("chats.card")[1].tree.title, "ENG-1 · Example issue 1")
end

tests["the first message of a chat holds the issue's title, link and description"] = function(t)
	local ext = synced(t, { description = "It loses items." })
	local start = node(ext.run("open", { args = { issue = "i-1" } }).tree, "start")
	t.equal(start.action.reference, "linear:ENG-1")
	t.contains(start.action.text, "Example issue 1\nhttps://linear.app/example/issue/ENG-1\n\nIt loses items.")
end

return tests
