-- The comment a turn's end proposes: one for each turn, with the turn's own answer, and the
-- same one when the turn is heard again.

local world = require("./_world")

local SIGNED = "\n\n— written by Nutria for the chat “Fix the cart”"

local function ended(ext, turn)
	local answer = ext.run("on_turn_end", { event = "turn.ended", chat = "c1", project = "shop", turn = turn })
	return answer and answer.propose
end

local tests = {}

tests["two turns that ended before the first is heard are proposed apart, in order"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local first = chat.turn("The first answer.")
	local second = chat.turn("The second answer.")
	local ext = world.start(t, nil, chat)
	local one, two = ended(ext, first), ended(ext, second)
	t.equal(one.text, "The first answer." .. SIGNED)
	t.equal(two.text, "The second answer." .. SIGNED)
	t.equal(one.title, "Comment on ENG-1")
	t.ok(one.confirm.args.id ~= two.confirm.args.id, "each has its own comment")
	t.equal(one.undo.args.id, one.confirm.args.id)
end

tests["a turn heard again after a restart proposes the same comment"] = function(t)
	local chat = world.chat("linear:ENG-1")
	ended(world.start(t, nil, chat), chat.turn("Before."))
	local turn = chat.turn("The answer.")
	local ext = world.start(t, nil, chat)
	local once = ended(ext, turn)
	-- The server stopped before it kept the proposal: the hook runs again, in a new start.
	chat.turn("A later answer.")
	local again = ended(world.start(t, nil, chat, ext.storage()), turn)
	t.equal(again, once)
end

tests["a hook cut before it kept its place proposes the turn once it runs again"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local turn = chat.turn("The answer.")
	local cut = t.start({
		answers = {
			["chats.list"] = chat.list,
			["chats.read"] = function()
				error("the server is stopping")
			end,
		},
	})
	t.contains(
		t.fails(cut.run, "on_turn_end", { event = "turn.ended", chat = "c1", project = "shop", turn = turn }),
		"the server is stopping"
	)
	local ext = world.start(t, nil, chat, cut.storage())
	t.equal(ended(ext, turn).text, "The answer." .. SIGNED)
end

tests["a turn before the last one proposed is not proposed again"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local first, second = chat.turn("The first answer."), chat.turn("The second answer.")
	local ext = world.start(t, nil, chat)
	ended(ext, first)
	ended(ext, second)
	t.equal(ended(ext, first), nil)
end

tests["the place a version before this one kept is gone on from"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local first = chat.turn("The first answer.")
	local ext = world.start(t, nil, chat, { ["read/c1"] = first })
	t.equal(ended(ext, first), nil, "proposed by that version")
	t.equal(ended(ext, chat.turn("The second answer.")).text, "The second answer." .. SIGNED)
end

tests["only what follows the agent's last step is the answer, page after page"] = function(t)
	local chat = world.chat("linear:ENG-1")
	chat.per_page = 1
	chat.add({ kind = "turn_started" })
	chat.add({ kind = "text", delta = "Looking at it." })
	chat.add({ kind = "tool" })
	chat.add({ kind = "text", delta = "Fixed " })
	chat.add({ kind = "usage" })
	chat.add({ kind = "text", delta = "it." })
	local turn = chat.add({ kind = "turn_ended", outcome = "completed" })
	t.equal(ended(world.start(t, nil, chat), turn).text, "Fixed it." .. SIGNED)
end

tests["a turn that didn't complete, or said nothing, proposes nothing"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local ext = world.start(t, nil, chat)
	t.equal(ended(ext, chat.turn("Half an answer.", "interrupted")), nil)
	t.equal(ended(ext, chat.turn("  \n")), nil)
	t.equal(ended(ext, chat.turn("A whole one.")).text, "A whole one." .. SIGNED)
end

tests["a chat linked to no issue proposes nothing and reads nothing"] = function(t)
	local chat = world.chat(nil)
	local ext = world.start(t, nil, chat)
	t.equal(ended(ext, chat.turn("The answer.")), nil)
	t.equal(#ext.calls("chats.read"), 0)
end

tests["a long answer is cut to 2 KiB, on a character's start"] = function(t)
	local chat = world.chat("linear:ENG-1")
	local said = ended(world.start(t, nil, chat), chat.turn("x" .. string.rep("ñ", 2000))).text
	t.equal(said, "x" .. string.rep("ñ", 1023) .. SIGNED)
end

-- What Confirm is given of `proposed`.
local function confirm(proposed, with)
	local call = { args = proposed.confirm.args, text = proposed.text, automatic = false, chat = "c1" }
	for field, value in with or {} do
		call[field] = value
	end
	return call
end

tests["confirm writes the comment once, however many times it runs"] = function(t)
	local linear, chat = world.linear({ world.issue(1) }), world.chat("linear:ENG-1")
	local ext = world.start(t, linear, chat)
	local proposed = ended(ext, chat.turn("The answer."))
	t.equal(ext.run("comment", confirm(proposed)), nil)
	t.equal(ext.run("comment", confirm(proposed)), nil)
	t.equal(linear.count("CommentCreate"), 1)
	local written = linear.comments[proposed.confirm.args.id]
	t.equal(written.body, "The answer." .. SIGNED)
	t.equal(written.issueId, "ENG-1")
	t.equal(ext.run("uncomment", { args = proposed.undo.args }), nil)
	t.equal(linear.comments, {})
end

tests["an edited text keeps its last line once, and says when nobody clicked"] = function(t)
	local linear, chat = world.linear({ world.issue(1) }), world.chat("linear:ENG-1")
	local ext = world.start(t, linear, chat)
	local proposed = ended(ext, chat.turn("The answer."))
	local id = proposed.confirm.args.id
	ext.run("comment", confirm(proposed, { text = "My words." }))
	t.equal(linear.comments[id].body, "My words." .. SIGNED)
	linear.comments = {}
	ext.run("comment", confirm(proposed, { automatic = true }))
	t.equal(linear.comments[id].body, "The answer." .. SIGNED .. ", without a click")
end

tests["what Linear didn't take says so, and what it may have taken fails"] = function(t)
	local linear, chat = world.linear({ world.issue(1) }), world.chat("linear:ENG-1")
	local ext = world.start(t, linear, chat)
	local proposed = ended(ext, chat.turn("The answer."))
	linear.fail = function(name)
		return name == "Comment" and { status = 503, headers = {}, body = "" }
	end
	t.contains(ext.run("comment", confirm(proposed)).why, "nothing was sent")
	linear.fail = function(name)
		return name == "CommentCreate"
			and { status = 400, headers = {}, body = '{"errors":[{"message":"Body is too long"}]}' }
	end
	local said = ext.run("comment", confirm(proposed))
	t.equal(said.written, false)
	t.contains(said.why, "Body is too long")
	linear.fail = function(name)
		return name == "CommentCreate" and { status = 502, headers = {}, body = "" }
	end
	t.contains(t.fails(ext.run, "comment", confirm(proposed)), "may or may not have been made")
end

return tests
