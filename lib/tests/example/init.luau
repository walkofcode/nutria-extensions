-- A list of notes, kept as the JSON of an array, that uses each module of the library.

local Ids = require("./lib/ids")
local Pages = require("./lib/pages")
local Text = require("./lib/text")
local Words = require("./lib/words")
local json = require("./lib/json")

local NOTES = "example/notes"

local function notes()
	return json.decode(nutria.storage.get("notes") or "[]")
end

local function row(note)
	return { t = "item", key = note.id, title = Text.first_chars(note.text, 40) }
end

local function more(n)
	return { ["do"] = "ext.call", handler = "more", args = { after = n } }
end

local handlers = {}

function handlers.check_account()
	return { connected = Words.pair("Connected", "Conectada") }
end

function handlers.add(input)
	local kept = notes()
	local note = { id = Ids.new_id(), text = Text.trimmed(input.text) }
	table.insert(kept, note)
	nutria.storage.set("notes", json.encode(kept))
	return note.id
end

-- Publishes the notes in `input.scope`; the command, which gives no input, for the whole machine.
function handlers.show(input)
	local children = Pages.rows(notes(), 0, Pages.budget(), row, more)
	if #children == 0 then
		table.insert(children, { t = "empty", key = "none", text = Words.pair("No notes", "Sin notas") })
	end
	local tree = { t = "list", title = Words.pair("Notes", "Notas"), children = children }
	Pages.publish(NOTES, input and input.scope or "machine", tree, function()
		nutria.log("first")
	end)
end

function handlers.more(input)
	return Pages.rows(notes(), input.args.after, Pages.budget(), row, more)
end

-- What an account removed and added again finds: nothing.
function handlers.lose_storage()
	for _, key in nutria.storage.keys() do
		nutria.storage.delete(key)
	end
end

return handlers
