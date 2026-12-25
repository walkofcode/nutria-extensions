local world = require("./_world")
local json = require("../json")

return {
	["refused storage upload explains the failure and never attaches"] = function(t)
		local linear = world.linear({world.issue(1)})
		local original = linear.answer
		linear.answer = function(call)
			if call.method == "PUT" then return {status = 403, headers = {}, body = ""} end
			local op = json.decode(call.body)
			if op.operationName ~= "FileUpload" then return original(call) end
			return {status = 200, headers = {}, body = json.encode({data = {fileUpload = {
				success = true, uploadFile = {uploadUrl = "https://storage.googleapis.com/example/upload",
					assetUrl = "https://uploads.linear.app/example/shot", headers = {}},
			}}})}
		end
		local ext = world.start(t, linear)
		local ok, why = pcall(ext.run, "attach", {args = {issue = "i-1"}, file = {name = "shot.png", data = "AP8="}})
		t.equal(ok, false)
		t.contains(tostring(why), "HTTP 403")
		t.equal(linear.count("Attach"), 0)
	end,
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
	["attachment uploads binary data before linking the asset"] = function(t)
		local linear = world.linear({world.issue(1)})
		local original, calls = linear.answer, {}
		linear.answer = function(call)
			if call.method == "PUT" then
				table.insert(calls, call)
				return {status = 200, headers = {}, body = ""}
			end
			local op = json.decode(call.body)
			if op.operationName == "Issue" then return original(call) end
			table.insert(calls, op)
			local data = if op.operationName == "FileUpload" then {fileUpload = {success = true, uploadFile = {
				uploadUrl = "https://storage.googleapis.com/example/upload", assetUrl = "https://uploads.linear.app/example/shot",
				headers = {{key = "X-Example", value = "signed"}},
			}}} else {attachmentCreate = {success = true}}
			return {status = 200, headers = {}, body = json.encode({data = data})}
		end
		local ext = world.start(t, linear)
		local answer = ext.run("attach", {args = {issue = "i-1"}, file = {name = "shot.png", data = "AP8="}})
		t.contains(answer, "ENG-1")
		t.equal(calls[1].variables.size, 2)
		t.equal(calls[2].body_base64, "AP8=")
		t.equal(calls[2].headers.Authorization, nil)
		t.equal(calls[2].headers["X-Example"], "signed")
		t.equal(calls[3].variables.input.issueId, "i-1")
		t.equal(calls[3].variables.input.title, "shot.png")
		ext.run("attach", {args = {issue = "i-1", title = "The login page"}, file = {name = "shot.png", data = "AP8="}})
		t.equal(calls[6].variables.input.title, "The login page")
	end,
}
