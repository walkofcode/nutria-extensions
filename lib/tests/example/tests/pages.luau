-- A list drawn by pages, and published only when it changed.

local Pages = require("../lib/pages")
local json = require("../lib/json")

local function kept(count)
	local notes = {}
	for n = 1, count do
		table.insert(notes, { id = `n-{n}`, text = `Note {n}` })
	end
	return { notes = json.encode(notes) }
end

local function row(text)
	return { t = "item", key = text, title = text }
end

local function more(n)
	return { after = n }
end

local function published(ext)
	return #ext.calls("ui.publish")
end

return {
	["a list goes on where its page ended, until its end"] = function(t)
		local ext = t.start({ storage = kept(120) })
		ext.run("show", {})
		local page = ext.published("example/notes").children
		local seen = 0
		for _, left in { 70, 20 } do
			t.equal(#page, 51)
			seen += 50
			t.equal(page[50].key, `n-{seen}`)
			t.equal(page[51].t, "more")
			t.equal(page[51].title, { en = `{left} more`, es = `{left} más` })
			t.equal(page[51].action.args.after, seen)
			page = ext.run("more", { args = page[51].action.args })
		end
		t.equal(#page, 20)
		t.equal(page[20].key, "n-120")
	end,
	["the lists of a tree share its room"] = function(t)
		local room = { bytes = 1000, nodes = 3 }
		t.equal(#Pages.rows({ "a", "b" }, 0, room, row, more), 2)
		local second = Pages.rows({ "c", "d" }, 0, room, row, more)
		t.equal(#second, 2)
		t.equal({ second[1].key, second[2].action.after }, { "c", 1 })
	end,
	["a row past the bytes left is asked for with the rest"] = function(t)
		local size = #json.encode(row("a")) + 1
		local page = Pages.rows({ "a", "b" }, 0, { bytes = 2 * size - 1, nodes = 9 }, row, more)
		t.equal({ page[1].key, page[2].t }, { "a", "more" })
	end,
	["a list of nothing has no rows, and nothing to ask for"] = function(t)
		t.equal(#Pages.rows({}, 0, Pages.budget(), row, more), 0)
	end,
	["what is up already is not published again"] = function(t)
		local ext = t.start({ storage = kept(1) })
		ext.run("show", {})
		ext.run("show", {})
		t.equal(published(ext), 1)
		ext.run("add", { text = "Another" })
		ext.run("show", {})
		t.equal(published(ext), 2)
		t.equal(#ext.published("example/notes").children, 2)
		t.equal(#ext.logs(), 1, "what runs before the first time")
	end,
	["each place and each account has its own"] = function(t)
		local ext = t.start({ storage = kept(1) })
		local chat = { chat = "c1" }
		for _ = 1, 2 do
			ext.run("show", {})
			ext.run("show", { scope = chat })
		end
		t.equal(published(ext), 2)
		t.ok(ext.published("example/notes", chat))
		ext.account("work", "Work")
		ext.run("add", { text = "Another" })
		ext.run("show", {})
		t.equal(published(ext), 3)
		ext.account("default")
		ext.run("show", {})
		t.equal(published(ext), 3)
	end,
	["an account whose storage went has nothing up"] = function(t)
		local ext = t.start({ storage = kept(1) })
		ext.run("show", {})
		ext.run("lose_storage", {})
		ext.run("add", { text = "Another" })
		ext.run("show", {})
		t.equal(published(ext), 2)
		t.equal(#ext.logs(), 2, "what runs before the first time")
	end,
}
