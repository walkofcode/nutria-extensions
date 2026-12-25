local world = require("./_world")
local json = require("../json")

return {
	["a document opens read-only with a link to the original"] = function(t)
		local linear = world.linear({})
		local original = linear.answer
		linear.answer = function(call)
			local sent = json.decode(call.body)
			if sent.operationName ~= "ReadDocument" then return original(call) end
			return {status = 200, headers = {}, body = json.encode({data = {document = {
				id = "doc", title = "Release", content = "Read me", url = "https://linear.app/example/document/release",
			}}})}
		end
		local ext = world.start(t, linear)
		local input = {args = {id = "doc"}}
		local doc = ext.run("documents", input)
		local view = ext.run("read_document", input).tree
		t.equal(view.children[1].action.url, doc.url)
		t.equal(view.children[2].text, doc.content)
	end,
	["board groups workflow names independently and keeps the search filter"] = function(t)
		local linear = world.linear({world.issue(1), world.issue(2, {
			state = { id = "review", name = "Review", type = "started" },
		}), world.issue(3)})
		local ext = world.start(t, linear)
		local board = ext.run("board", {args = {project = "Spring"}})
		t.equal(#board.groups, 2)
		t.equal(board.groups[1].state, "Todo")
		t.equal(#board.groups[1].issues, 2)
		t.equal(board.groups[2].issues[1].identifier, "ENG-2")
		t.equal(linear.asked[#linear.asked].variables.filter.project.name.eqIgnoreCase, "Spring")
	end,
}
