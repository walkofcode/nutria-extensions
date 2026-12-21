-- The tree made of what git says: each file with its counts and lines, and what can't be shown.

-- A git that answers by its subcommand: `with` says what, as its output or as the whole answer.
local function git(with)
	return function(call)
		for n, arg in call.args do
			local said = with[arg]
			if arg == "diff" then
				said = if table.find(call.args, "--numstat")
					then with.numstat
					elseif table.find(call.args, "--no-index") then with.new
					else with.diff
			end
			if said then
				return if type(said) == "table" then said else { code = 0, stdout = said, stderr = "", cut = false }
			end
		end
		return { code = 1, stdout = "", stderr = "", cut = false }
	end
end

local function start(t, with, settings)
	return t.start({
		settings = settings,
		answers = {
			["process.run"] = git(with),
			["chats.checkout"] = function()
				return { project = "shop", folder = "/projects/shop" }
			end,
		},
	})
end

local function tree(ext)
	ext.run("on_turn_end", { event = "turn.ended", chat = "c1", project = "shop", turn = 3 })
	return ext.published("changes/files", { chat = "c1" })
end

local function node(tree, key)
	for _, child in tree.children do
		if child.key == key then
			return child
		end
	end
	return nil
end

local function patch(path, lines)
	return `diff --git a/{path} b/{path}\nindex 1..2 100644\n--- a/{path}\n+++ b/{path}\n@@ -1,2 +1,2 @@\n{lines}`
end

local CART = patch("src/cart.ts", " keep\n-old\n+new\n")

local tests = {}

tests["the panel labels are bilingual and paths stay literal"] = function(t)
	local ext = start(t, {
		["rev-parse"] = "abc\n",
		numstat = "-\t-\tRefresh\0",
		diff = "",
		["ls-files"] = "",
	})
	local function both(text)
		t.ok(type(text.en) == "string" and #text.en > 0, "missing English")
		t.ok(type(text.es) == "string" and #text.es > 0, "missing Spanish")
	end
	local first = ext.run("render_files", {})
	both(first.title)
	both(first.children[1].text)
	both(first.children[2].title)
	local list = tree(ext)
	both(list.title)
	both(node(list, "filter").children[1].title)
	both(node(list, "refresh").title)
	t.equal(node(list, "file-1").title, "Refresh")
	both(node(list, "file-1").note)
end

tests["each changed file is shown with its lines"] = function(t)
	local said = tree(start(t, {
		["rev-parse"] = "abc\n",
		numstat = "1\t1\tsrc/cart.ts\0-\t-\tlogo.png\0",
		diff = CART .. "diff --git a/logo.png b/logo.png\nBinary files a/logo.png and b/logo.png differ\n",
		["ls-files"] = "",
	}))
	t.equal(said.title.es, "2 archivos modificados · +1 −1")
	t.equal(node(said, "refresh").title.es, "Actualizar")
	t.equal(node(said, "file-1").note.es, "binario")
	t.equal(said.title.en, "2 files changed · +1 −1")
	t.equal(node(said, "file-1").title, "logo.png")
	t.equal(node(said, "file-1").note.en, "binary")
	t.equal(node(said, "file-2").text, CART)
end

tests["a path git quotes is read back"] = function(t)
	local quoted = string.gsub(CART, "a/src/cart.ts b/src/cart.ts", '"a/t\\303\\261\\tx" "b/t\\303\\261\\tx"')
	local said = tree(start(t, {
		["rev-parse"] = "abc\n",
		numstat = "1\t1\tt\195\177\tx\0",
		diff = quoted,
		["ls-files"] = "",
	}))
	t.equal(node(said, "file-1").text, quoted)
end

tests["new files are listed as the setting says"] = function(t)
	local with = {
		["rev-parse"] = "abc\n",
		numstat = "",
		["ls-files"] = "notes.md\0",
		new = { code = 1, stdout = patch("notes.md", "+one\n"), stderr = "", cut = false },
	}
	t.equal(tree(start(t, with)).title.en, "1 file changed · +1 −0")
	t.equal(tree(start(t, with, { show_untracked = false })).title.en, "No changes since the last commit")
end

tests["a file that changed while it was read says so"] = function(t)
	local said = tree(start(t, {
		["rev-parse"] = "abc\n",
		numstat = "5\t1\tsrc/cart.ts\0",
		diff = CART,
		["ls-files"] = "",
	}))
	t.contains(node(said, "file-1").note.en, "changed while it was read")
	t.ok(node(said, "changed"))
end

tests["a folder that can't be read says why"] = function(t)
	local function why(with)
		return tree(start(t, with)).children[1].text.en
	end
	t.contains(
		why({ ["rev-parse"] = { code = 128, stdout = "", stderr = "fatal: not a git repository", cut = false } }),
		"/projects/shop, is not in a git repository"
	)
	t.contains(
		why({ config = { code = 129, stdout = "", stderr = "unknown option: --no-lazy-fetch", cut = false } }),
		"git 2.44"
	)
end

tests["every filter the repository names is held off"] = function(t)
	local ext = start(t, {
		config = "filter.media.clean\0filter.media.process\0",
		["rev-parse"] = "abc\n",
		numstat = "",
		["ls-files"] = "",
	})
	tree(ext)
	for _, call in ext.calls("process.run") do
		t.ok(table.find(call.args, "core.hooksPath=/dev/null"), "no hook runs")
		if not table.find(call.args, "config") then
			t.ok(table.find(call.args, "filter.media.clean="), "no filter runs")
			t.ok(table.find(call.args, "filter.media.process="), "no filter runs")
		end
	end
end

tests["a filter is kept for its chat"] = function(t)
	local ext = start(t, {
		["rev-parse"] = "abc\n",
		numstat = "1\t1\tsrc/cart.ts\0",
		diff = CART,
		["ls-files"] = "",
	})
	ext.run("filter", { scope = { kind = "chat", chat = "c1" }, values = { filter = "docs/" } })
	t.contains(node(tree(ext), "none").text.en, "docs/")
	ext.run("filter", { scope = { kind = "chat", chat = "c1" }, values = { filter = "" } })
	t.ok(node(tree(ext), "file-1"))
end

tests["a chat removed leaves neither its id nor its filter in storage"] = function(t)
	local ext = start(t, {
		["rev-parse"] = "abc\n",
		numstat = "1\t1\tsrc/cart.ts\0",
		diff = CART,
		["ls-files"] = "",
	})
	ext.run("filter", { scope = { kind = "chat", chat = "c1" }, values = { filter = "typed-words" } })
	ext.run("on_turn_end", { event = "turn.ended", chat = "c2", project = "shop", turn = 3 })
	t.contains(t.json(ext.storage()), "typed-words")
	ext.run("on_chat_removed", { event = "chat.removed", chat = "c1", project = "shop" })
	local stored = t.json(ext.storage())
	t.ok(not string.find(stored, "c1", 1, true), "c1 is kept in " .. stored)
	t.ok(not string.find(stored, "typed-words", 1, true), "the filter is kept in " .. stored)
	t.equal(ext.storage()["kept"], { "c2" })
	t.equal(ext.published("changes/files", { chat = "c1" }), nil)
end

return tests
