-- Who the key set is, and the one item that needs you when Linear refuses it.

local List = require("./list")
local Words = require("./words")

local publish_list = List.publish_list
local REFUSED = Words.refused_key

-- Who is signed in, kept as `account`: `refused`, when the key Linear refused was set, with the
-- item that needs you about it; `name`, `id`, `email` and `key_at`, who the key set then is.
local function account()
	return nutria.storage.get("account") or {}
end

-- Settles the item a refused key added, if any.
local function settle(kept)
	if kept.item then
		nutria.needs_you.done(kept.item)
		kept.item = nil
	end
end

-- Keeps that Linear refused the key set at `set_at`: one item needs you, and the key is not
-- sent again. Another key refused gets an item of its own: the last one's may be done or skipped.
local function refused(kept, set_at)
	if kept.refused ~= set_at then
		settle(kept)
	end
	kept.refused = set_at
	kept.key_at = nil
	kept.name = nil
	kept.item = kept.item or nutria.needs_you.add(Words.refused_of(nutria.account().name))
	nutria.storage.set("account", kept)
	publish_list(REFUSED)
end

return {
	account = account,
	settle = settle,
	refused = refused,
}
