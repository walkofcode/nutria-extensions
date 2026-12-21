-- Changes: a chat's checkout as git sees it. Each file changed since the last commit (and, as
-- the show_untracked setting says, each new file git doesn't track) with what was added and
-- removed, and its hunks. It is read when the chat's turn ends and when asked (Refresh, or a
-- filter), and kept as the chat's panel member.
--
-- git runs only to read: no command here writes the repository, its index, its objects or a
-- ref, and none starts a command the repository's configuration names. It runs without hooks,
-- a credential helper, a file system monitor, an external diff, a text conversion or any of
-- the configured filters, fetches no object a partial clone lacks (--no-lazy-fetch), never
-- looks into a submodule's work tree, and never takes the index's lock (--no-optional-locks),
-- so an agent working in the checkout is never in its way. A git that can't be held to that
-- reads nothing.

local handlers = {}

local function words(en, es)
	return { en = en, es = es }
end

local function unread(why)
	local en = if type(why) == "table" then why.en else why
	local es = if type(why) == "table" then why.es else why
	return words(`Its checkout could not be read: {en}`, `No se pudo leer la carpeta de trabajo: {es}`)
end

local KEY = "changes/files"

-- What one chat's tree carries, so a large change stays far within a tree's limits (256 KiB,
-- 2,000 nodes) and within what the extension may keep: the files listed, one file's hunks in
-- lines and bytes, and every file's hunks together, as JSON holds them.
local MAX_FILES = 100
local MAX_FILE_LINES = 150
local MAX_FILE_BYTES = 12 * 1024
local MAX_HUNK_BYTES = 64 * 1024

-- The new files whose lines are read, of those git doesn't track.
local MAX_NEW_READ = 10

-- The entries read of each list git gives: a checkout with more is read in part, so a handler
-- keeps within its run limit however many files changed.
local MAX_READ = 2000

-- The chats whose trees are kept: the one least recently read is taken down past these, and
-- shows again once its turn ends or it is refreshed.
local MAX_CHATS = 24

local GIT = {
	"--no-pager",
	"--no-optional-locks",
	"--no-lazy-fetch",
	"-c",
	"core.hooksPath=/dev/null",
	"-c",
	"credential.helper=",
	"-c",
	"core.fsmonitor=false",
	"-c",
	"core.quotePath=false",
	"-c",
	"submodule.recurse=false",
}

-- A diff with no external diff or text conversion, a submodule by its commit alone.
local DIFF = {
	"diff",
	"--no-ext-diff",
	"--no-textconv",
	"--no-color",
	"--no-renames",
	"--ignore-submodules=dirty",
	"--submodule=short",
	"--src-prefix=a/",
	"--dst-prefix=b/",
}

-- What `read` finds when git can't be held to reading.
local UNSAFE = "unsafe"

-- Each list's items, in order, in one list.
local function joined(...)
	local all = {}
	for _, list in { ... } do
		for _, item in list do
			table.insert(all, item)
		end
	end
	return all
end

-- git with `args`, in `chat`'s checkout as the server records it, with `held` holding the
-- repository's filters off: its code, what it wrote and said, and whether that was cut.
local function git(chat, held, args)
	return nutria.process.run("git", joined(GIT, held, args), { chat = chat })
end

local function first_line(text)
	return string.match(text, "^%s*([^\n]*)") or ""
end

-- What `what` failed with, as one line: git's own words, its error first, else its code.
local function failed(what, ran)
	local said = string.match(ran.stderr, "fatal: [^\n]*")
		or string.match(ran.stderr, "error: [^\n]*")
		or first_line(ran.stderr)
	if said == "" then
		return words(`{what}: it ended with code {ran.code}`, `{what}: terminó con el código {ran.code}`)
	end
	return what .. ": " .. said
end

-- The bytes `text` takes in a tree, as JSON holds it: at most six for each character JSON
-- escapes.
local function json_bytes(text)
	local _, escaped = string.gsub(text, '[%c"\\]', "")
	return #text + 5 * escaped
end

-- Lines added and removed in one file's patch, and its lines in all, hunk headers aside.
local function counted(patch)
	local added, removed, lines, in_hunk = 0, 0, 0, false
	for line in string.gmatch(patch, "([^\n]*)\n") do
		local mark = string.sub(line, 1, 1)
		if string.sub(line, 1, 2) == "@@" then
			in_hunk = true
		elseif in_hunk and mark == "+" then
			added += 1
			lines += 1
		elseif in_hunk and mark == "-" then
			removed += 1
			lines += 1
		elseif in_hunk then
			lines += 1
		end
	end
	return added, removed, lines
end

-- The entries of a list git wrote with `-z`.
local function entries(text)
	local all = string.split(text, "\0")
	if all[#all] == "" then
		table.remove(all)
	end
	return all
end

-- `text`'s first `at_most` files, as `git diff` writes them: one patch for each `diff --git`
-- line.
local function patches(text, at_most)
	local all = {}
	if string.sub(text, 1, 11) ~= "diff --git " then
		return all
	end
	local start = 1
	while #all < at_most do
		local at = string.find(text, "\ndiff --git ", start, true)
		if not at then
			table.insert(all, string.sub(text, start))
			return all
		end
		table.insert(all, string.sub(text, start, at))
		start = at + 1
	end
	return all
end

-- What a backslash names in a path git quoted.
local ESCAPES = {
	a = "\a",
	b = "\b",
	t = "\t",
	n = "\n",
	v = "\v",
	f = "\f",
	r = "\r",
	['"'] = '"',
	["\\"] = "\\",
}

-- A path git quoted, from just after its opening quote in `text`, and what follows its
-- closing one; none for one that isn't quoted as git quotes.
local function unquoted(text)
	local out, at = {}, 1
	while at <= #text do
		local c = string.sub(text, at, at)
		if c == '"' then
			return table.concat(out), string.sub(text, at + 1)
		elseif c ~= "\\" then
			table.insert(out, c)
			at += 1
		elseif ESCAPES[string.sub(text, at + 1, at + 1)] then
			table.insert(out, ESCAPES[string.sub(text, at + 1, at + 1)])
			at += 2
		elseif string.match(string.sub(text, at + 1, at + 3), "^[0-7][0-7][0-7]$") then
			table.insert(out, string.char(tonumber(string.sub(text, at + 1, at + 3), 8)))
			at += 4
		else
			return nil
		end
	end
	return nil
end

-- The path a patch is about, from its `diff --git a/P b/P` line: with no renames both sides
-- name it, so it is the first half (read back where git quoted it); none for a line that
-- doesn't say one path twice.
local function patch_path(patch)
	local line = string.match(patch, "^diff %-%-git ([^\n]*)")
	if not line then
		return nil
	end
	if string.sub(line, 1, 1) == '"' then
		local from, rest = unquoted(string.sub(line, 2))
		local to = rest and string.sub(rest, 1, 2) == ' "' and unquoted(string.sub(rest, 3))
		if from and to and string.sub(from, 1, 2) == "a/" and to == "b/" .. string.sub(from, 3) then
			return string.sub(from, 3)
		end
		return nil
	end
	local size = (#line - 5) // 2
	local path = string.sub(line, 3, 2 + size)
	if string.sub(line, 1, 2) == "a/" and string.sub(line, 3 + size) == " b/" .. path then
		return path
	end
	return nil
end

-- The settings that hold off each filter the configuration of `chat`'s checkout names (its
-- clean, smudge and long-running commands emptied, none required), so no read starts one; or
-- UNSAFE when this git can't be held to reading, or why the configuration can't be read.
local function filters_held(chat)
	local listed = git(chat, {}, { "config", "--null", "--name-only", "--get-regexp", "^filter\\." })
	if listed.code == 129 or string.find(listed.stderr, "unknown option", 1, true) then
		return nil, UNSAFE
	end
	if listed.code ~= 0 and listed.code ~= 1 then
		return nil, failed("git config", listed)
	end
	if listed.cut then
		return nil, words("its configuration names over 4 MiB of filters", "la configuración contiene más de 4 MiB de filtros")
	end
	local seen, held = {}, {}
	for _, name in entries(listed.stdout) do
		local driver = string.match(name, "^filter%.(.+)%.[^.]+$")
		if driver and not seen[driver] then
			seen[driver] = true
			-- A name with `=` can't be given to `-c`, so it can't be held off.
			if string.find(driver, "=", 1, true) then
				return nil, words(`its filter {driver} can't be held off`, `no se puede desactivar el filtro {driver}`)
			end
			for _, setting in { "clean=", "smudge=", "process=", "required=false" } do
				table.insert(held, "-c")
				table.insert(held, "filter." .. driver .. "." .. setting)
			end
		end
	end
	return held
end

-- Whether `path` holds the filter's text, whatever its case; every path does an empty one's.
local function shows(path, filter)
	return filter == "" or string.find(string.lower(path), string.lower(filter), 1, true) ~= nil
end

-- What git says of `chat`'s checkout, or why it can't say: { files, unread, cut, changed },
-- each file { path, added, removed, binary, new, patch, why } (counts unknown for a new file
-- not read), `unread` the files past what is read of each list, `changed` when the checkout
-- changed between the read of the counts and that of the hunks. A folder that isn't in a git
-- repository says so: { outside = true }, and one this git can't be held to reading in:
-- { unsafe = true }. The new files whose lines are read are first those `filter` shows.
local function read(chat, untracked, filter)
	local held, problem = filters_held(chat)
	if problem == UNSAFE then
		return { unsafe = true }
	elseif problem then
		return { why = problem }
	end
	local head = git(chat, held, { "rev-parse", "--verify", "--quiet", "HEAD^{commit}" })
	if head.code ~= 0 and head.code ~= 1 then
		if string.find(head.stderr, "not a git repository", 1, true) then
			return { outside = true }
		end
		return { why = failed("git rev-parse", head) }
	end
	-- A repository with no commit yet: its files changed since nothing.
	local base = "HEAD"
	if head.code == 1 then
		local empty = git(chat, held, { "hash-object", "-t", "tree", "--stdin" })
		if empty.code ~= 0 then
			return { why = failed("git hash-object", empty) }
		end
		base = first_line(empty.stdout)
	end
	local numstat = git(chat, held, joined(DIFF, { "--relative", "--numstat", "-z", base, "--" }))
	if numstat.code ~= 0 then
		return { why = failed("git diff", numstat) }
	end
	local files = {}
	local rows = entries(numstat.stdout)
	-- Cut, the list's last entry may be part of one: it is none.
	if numstat.cut then
		table.remove(rows)
	end
	local unread = math.max(#rows - MAX_READ, 0)
	for n, row in rows do
		if n > MAX_READ then
			break
		end
		local added, removed, path = string.match(row, "^([%d%-]+)\t([%d%-]+)\t(.+)$")
		if path then
			table.insert(files, {
				path = path,
				added = tonumber(added) or 0,
				removed = tonumber(removed) or 0,
				binary = added == "-",
			})
		end
	end
	local cut = numstat.cut
	local changed = false
	if #files > 0 then
		local patch = git(chat, held, joined(DIFF, { "--relative", base, "--" }))
		if patch.code ~= 0 then
			return { why = failed("git diff", patch) }
		end
		-- Each patch goes to the file it names: the checkout may have changed since the counts
		-- were read. Cut, the last patch may be part of one: it is none.
		local all = patches(patch.stdout, MAX_READ + 1)
		if patch.cut then
			table.remove(all)
		end
		local by_path = {}
		for _, text in all do
			local path = patch_path(text)
			if path then
				by_path[path] = text
			end
		end
		local listed = {}
		for _, file in files do
			listed[file.path] = true
			file.patch = by_path[file.path]
			if file.patch then
				continue
			elseif patch.cut then
				file.why = words("not read: git wrote over 4 MiB", "sin leer: git generó más de 4 MiB")
			else
				file.why = words("changed while it was read", "cambió durante la lectura")
				changed = true
			end
		end
		-- A patch of a file numstat didn't list is a change only when its list was read whole:
		-- past the entries read (or a cut), the file is one of those left unread.
		if unread == 0 and not numstat.cut then
			for path in by_path do
				changed = changed or not listed[path]
			end
		end
	end
	if untracked then
		local others = git(chat, held, { "ls-files", "--others", "--exclude-standard", "-z" })
		if others.code ~= 0 then
			return { why = failed("git ls-files", others) }
		end
		cut = cut or others.cut
		local paths = entries(others.stdout)
		if others.cut then
			table.remove(paths)
		end
		unread += math.max(#paths - MAX_READ, 0)
		-- The new files whose lines are read: those the filter shows, then the others, in order.
		local reading, chosen = {}, 0
		for _, shown_first in { true, false } do
			for n, path in paths do
				if n > MAX_READ or chosen == MAX_NEW_READ then
					break
				end
				if path ~= "" and not reading[path] and shows(path, filter) == shown_first then
					reading[path] = true
					chosen += 1
				end
			end
		end
		for n, path in paths do
			if n > MAX_READ then
				break
			end
			if path ~= "" then
				local file = { path = path, new = true }
				if reading[path] then
					local shown = git(chat, held, joined(DIFF, { "--no-index", "--", "/dev/null", path }))
					if shown.code == 1 and string.find(shown.stdout, "\nBinary files ", 1, true) then
						file.binary = true
						file.added, file.removed = 0, 0
					elseif shown.code == 1 and #shown.stdout <= MAX_FILE_BYTES then
						file.patch = shown.stdout
						file.added, file.removed = counted(shown.stdout)
					elseif shown.code == 1 then
						file.why = words("new, over 12 KiB", "nuevo, supera los 12 KiB")
					else
						file.why = words("new, not read", "nuevo, sin leer")
					end
				else
					file.why = words("new, not read", "nuevo, sin leer")
				end
				table.insert(files, file)
			end
		end
	end
	table.sort(files, function(a, b)
		return a.path < b.path
	end)
	return { files = files, unread = unread, cut = cut, changed = changed }
end

local function plural(n, one, many)
	if n == 1 then
		return tostring(n) .. " " .. one
	end
	return tostring(n) .. " " .. many
end

local function counts(added, removed)
	return "+" .. tostring(added) .. " \u{2212}" .. tostring(removed)
end

local function refresh_action()
	return {
		t = "action",
		key = "refresh",
		title = words("Refresh", "Actualizar"),
		action = { ["do"] = "ext.call", handler = "refresh" },
	}
end

-- The filter: the text a file's path holds to be shown.
local function filter_form(filter)
	return {
		t = "form",
		key = "filter",
		children = {
			{
				t = "field",
				name = "filter",
				title = words("Show files whose path holds", "Mostrar archivos cuya ruta contenga"),
				input = { kind = "text", value = filter },
			},
		},
		submit = { ["do"] = "ext.call", handler = "filter" },
	}
end

-- A tree saying only `message`, with Refresh.
local function saying(message)
	return {
		t = "list",
		title = words("Changes", "Cambios"),
		children = { { t = "empty", text = message }, refresh_action() },
	}
end

-- The tree of what `read` found, its files' paths holding `filter` (all when empty).
local function tree_of(found, filter)
	local shown, added, removed = {}, 0, 0
	for _, file in found.files do
		added += file.added or 0
		removed += file.removed or 0
		if shows(file.path, filter) then
			table.insert(shown, file)
		end
	end
	local total = #found.files + found.unread
	local suffix = " · " .. counts(added, removed)
	local title = words(
		plural(total, "file changed", "files changed") .. suffix,
		plural(total, "archivo modificado", "archivos modificados") .. suffix
	)
	if #found.files == 0 then
		title = words("No changes since the last commit", "Sin cambios desde el último commit")
	end
	local children = { refresh_action() }
	if #found.files > 0 then
		table.insert(children, 1, filter_form(filter))
	end
	local budget = MAX_HUNK_BYTES
	local changed = found.changed
	for n, file in shown do
		if n > MAX_FILES then
			break
		end
		local key = "file-" .. tostring(n)
		-- A patch with no file header (a binary file, a mode alone, an empty file) has no lines
		-- to draw.
		local fits = file.patch
			and not file.why
			and not file.binary
			and string.find(file.patch, "\n+++ ", 1, true)
			and (file.added or 0) + (file.removed or 0) <= MAX_FILE_LINES
			and #file.patch <= MAX_FILE_BYTES
			and json_bytes(file.patch) <= budget
		-- Hunks whose counts aren't those read before them changed in between: not shown.
		if fits then
			local added, removed = counted(file.patch)
			if added ~= file.added or removed ~= file.removed then
				fits = false
				file.why = words("changed while it was read", "cambió durante la lectura")
				changed = true
			end
		end
		if fits then
			budget -= json_bytes(file.patch)
			table.insert(children, { t = "diff", key = key, text = file.patch })
		else
			local note
			if file.why and file.added then
				local prefix = counts(file.added, file.removed) .. " · "
				note = words(prefix .. file.why.en, prefix .. file.why.es)
			elseif file.why then
				note = file.why
			elseif file.binary then
				note = words("binary", "binario")
			elseif not file.patch then
				note = counts(file.added, file.removed)
			elseif (file.added or 0) + (file.removed or 0) > MAX_FILE_LINES or #file.patch > MAX_FILE_BYTES then
				local prefix = counts(file.added, file.removed) .. " · "
				note = words(prefix .. "its lines are too many to show here", prefix .. "demasiadas líneas para mostrarlas aquí")
			else
				local prefix = counts(file.added, file.removed) .. " · "
				note = words(prefix .. "not shown: the panel holds no more lines", prefix .. "no quedan líneas disponibles en el panel")
			end
			table.insert(children, { t = "item", key = key, title = file.path, note = note, icon = "file" })
		end
	end
	if changed then
		table.insert(children, {
			t = "empty",
			key = "changed",
			text = words("The checkout changed while it was read: Refresh to read it again", "La carpeta de trabajo cambió durante la lectura. Pulsa Actualizar para volver a leerla."),
		})
	end
	if #shown > MAX_FILES then
		table.insert(children, {
			t = "empty",
			key = "more",
			text = words(plural(#shown - MAX_FILES, "more file is", "more files are") .. " not listed", plural(#shown - MAX_FILES, "archivo más sin mostrar", "archivos más sin mostrar")),
		})
	end
	if found.unread > 0 then
		table.insert(children, {
			t = "empty",
			key = "unread",
			text = words(plural(found.unread, "more file was", "more files were") .. " not read", plural(found.unread, "archivo más sin leer", "archivos más sin leer")),
		})
	end
	if found.cut then
		table.insert(children, {
			t = "empty",
			key = "cut",
			text = words("git listed over 4 MiB of files: some are not listed", "La lista de archivos de git supera los 4 MiB. Faltan algunos archivos."),
		})
	end
	if #shown == 0 and #found.files > 0 then
		table.insert(children, { t = "empty", key = "none", text = words(
			`No changed file's path holds “{filter}”`, `Ninguna ruta modificada contiene «{filter}»`
		) })
	end
	return { t = "list", title = title, children = children }
end

-- The chats whose trees are kept, least recently read first. Changed only between two calls,
-- so handlers running at once never lose one another's change; kept in storage as it changes.
local kept = nil

-- The chats kept, loaded from storage the first time, and `chat` left out of them.
local function kept_but(chat)
	if kept == nil then
		local stored = nutria.storage.get("kept") or {}
		-- Another handler may have loaded it, and changed it, while this one waited.
		if kept == nil then
			kept = stored
		end
	end
	local now = {}
	for _, other in kept do
		if other ~= chat then
			table.insert(now, other)
		end
	end
	return now
end

local function keep(chat)
	local now = kept_but(chat)
	table.insert(now, chat)
	local gone = {}
	while #now > MAX_CHATS do
		table.insert(gone, table.remove(now, 1))
	end
	kept = now
	nutria.storage.set("kept", now)
	for _, old in gone do
		-- A chat that is no more has nothing to take down.
		pcall(nutria.ui.publish, KEY, { chat = old }, nil)
		nutria.storage.delete("filter/" .. old)
	end
end

-- Reads `chat`'s checkout and publishes what it found as the chat's tree.
local function refresh(chat)
	local filter = nutria.storage.get("filter/" .. chat) or ""
	local ok, checkout = pcall(nutria.chats.checkout, chat)
	local tree
	if not ok then
		tree = saying(words(`This chat has no checkout to show: {checkout}`, `El chat no tiene carpeta de trabajo: {checkout}`))
	else
		local untracked = nutria.settings.get("show_untracked", checkout.project) == "true"
		local read_ok, found = pcall(read, chat, untracked, filter)
		if not read_ok then
			tree = saying(unread(tostring(found)))
		elseif found.unsafe then
			tree = saying(words(
				"Changes reads nothing: this machine's git can't be kept from fetching objects or "
					.. "from running the repository's own commands, as git 2.44 and newer can.",
				"Cambios no puede leer el repositorio. Se necesita git 2.44 o posterior para impedir "
					.. "que git descargue objetos o ejecute comandos del repositorio."
			))
		elseif found.outside then
			tree = saying(words(
				`This chat's folder, {checkout.folder}, is not in a git repository.`,
				`La carpeta del chat, {checkout.folder}, no está en un repositorio de git.`
			))
		elseif found.why then
			tree = saying(unread(found.why))
		else
			tree = tree_of(found, filter)
		end
	end
	if not pcall(nutria.ui.publish, KEY, { chat = chat }, tree) then
		nutria.ui.publish(KEY, { chat = chat }, saying(words("Its changes are too large to show here.", "Los cambios son demasiado grandes para mostrarlos aquí.")))
	end
	keep(chat)
end

-- A chat's tree before its first read: no git runs in a render, which has half a second.
function handlers.render_files()
	return saying(words("Read when this chat's turn ends, or now with Refresh.", "Los cambios se leerán cuando termine el turno. Pulsa Actualizar para leerlos ahora."))
end

function handlers.on_turn_end(args)
	refresh(args.chat)
end

-- Refresh, pressed in a chat's panel.
function handlers.refresh(call)
	refresh(call.scope.chat)
end

-- The filter, sent from a chat's panel: kept for the chat, then read again.
function handlers.filter(call)
	local chat = call.scope.chat
	local filter = (call.values and call.values.filter) or ""
	if filter == "" then
		nutria.storage.delete("filter/" .. chat)
	else
		nutria.storage.set("filter/" .. chat, filter)
	end
	refresh(chat)
end

-- Nutria says `chat` was removed for good or its history cleared: the filter typed for it and
-- its place among the chats read go, and so does its tree, which a cleared chat still shows.
function handlers.on_chat_removed(args)
	local chat = args.chat
	kept = kept_but(chat)
	nutria.storage.set("kept", kept)
	nutria.storage.delete("filter/" .. chat)
	pcall(nutria.ui.publish, KEY, { chat = chat }, nil)
end

return handlers
