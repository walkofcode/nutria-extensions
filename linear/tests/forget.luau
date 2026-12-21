-- What Linear forgets of chats: the keys about them that 0.3.0 and earlier wrote, and a chat
-- Nutria says was removed.

local tests = {}

-- Storage as Linear 0.3.0 left it: a linked chat's last turn read and its comment's id, one
-- from before 0.2.0 that kept only a number, and what the sync keeps.
local OLD = {
	["read/c-linked"] = { turn = 12, from = 8, id = "comment-1" },
	["read/c-older"] = 7,
	["issue/i-1"] = { id = "i-1", identifier = "ENG-1", title = "Example issue 1" },
	cursor = "2026-01-02T10:00:01.000Z",
	ids_made = 3,
}

tests["a start sweeps what 0.3.0 kept about chats and keeps the rest"] = function(t)
	local ext = t.start({ storage = OLD })
	local stored = ext.storage()
	t.equal(stored["read/c-linked"], nil)
	t.equal(stored["read/c-older"], nil)
	t.equal(stored["issue/i-1"], OLD["issue/i-1"])
	t.equal(stored.cursor, OLD.cursor)
	t.equal(stored.ids_made, 3)
	local text = t.json(stored)
	t.ok(not string.find(text, "c-linked", 1, true), "a chat's id is kept in " .. text)
	t.ok(not string.find(text, "comment-1", 1, true), "a comment's id is kept in " .. text)
end

tests["a chat removed leaves nothing about it in storage"] = function(t)
	local ext = t.start({ storage = OLD })
	ext.run("on_chat_removed", { event = "chat.removed", chat = "c-linked", project = "shop" })
	local text = t.json(ext.storage())
	t.ok(not string.find(text, "c-linked", 1, true), "a chat's id is kept in " .. text)
	t.equal(ext.storage().cursor, OLD.cursor)
end

return tests
