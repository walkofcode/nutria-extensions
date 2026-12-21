local world = require("./_world")
local json = require("../json")
local tests = {}

tests["thread order, reply target and own edit"] = function(t)
	local linear = world.linear({ world.issue(1, { comments = { pageInfo = { hasNextPage = true, endCursor = "older" }, nodes = {
		{ id = "b", body = "second", createdAt = "2", user = { id = "u-1", name = "Sam" }, parent = { id = "a" } },
		{ id = "a", body = "first", createdAt = "1", user = { id = "u-2", name = "Alex" } },
	} } }) })
	local ext = world.start(t, linear)
	ext.run("sync", {})
	local view = ext.run("open", { args = { issue = "i-1" } })
	local found = {}
	for _, child in view.tree.children do found[child.key] = child end
	for _, child in found.comments.children do found[child.key] = child end
	t.equal(found["comment-1"].title, "Alex")
	t.equal(found.older.action.args.before, "older")
	t.equal(#found["comment-1"].children[2].children, 1)
	local own = found["comment-2"].children[2].children
	local reply = ext.run("compose", { args = own[1].action.args }).tree.children[1]
	t.equal(reply.submit.args.parent, "a")
	local edit = ext.run("compose", { args = own[2].action.args }).tree.children[1]
	t.equal(edit.children[1].input.value, "second")
	local new = ext.run("compose", { args = found.comment.action.args }).tree.children[1]
	for _, form in { new, reply, edit } do
		local args = form.submit.args
		linear.fail = function(op)
			if op == "CommentCreate" or op == "CommentUpdate" then
				local vars = linear.asked[#linear.asked].variables
				t.equal(vars.input.body, "Updated")
				t.equal(vars.input.parentId, args.parent)
				local key = if args.edit then "commentUpdate" else "commentCreate"
				return { status = 200, body = json.encode({ data = { [key] = {
					success = true, comment = { id = "example" },
				} } }) }
			end
		end
		t.equal(ext.run("post_comment", { args = args, values = { body = "Updated" } }).notice, "Comment saved")
	end
	linear.fail = function()
		return { status = 400, body = '{"errors":[{"message":"No access"}]}' }
	end
	t.contains(ext.run("post_comment", { args = reply.submit.args, values = { body = "Hi" } }).notice, "No access")
end

return tests
