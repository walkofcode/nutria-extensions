-- The history of each task: up to 50 runs, and the summary each one left. An extension has
-- 16 MiB for everything it keeps, so the history has 8: over that the oldest summaries go,
-- whichever task they are of, and their run stays and says so. The end of a run is written
-- before any room is made for its summary, so a full history never stops a task.

local Store = require("./store")
local Text = require("./lib/text")
local json = require("./lib/json")

local R = {}

R.KEPT = 50
local HISTORY_BYTES = 8 * 1024 * 1024
local SAID_CHARS = 2000

local function find(rows, once)
	for i, row in rows do
		if row.once == once then
			return row, i
		end
	end
	return nil
end

function R.rows(id)
	return nutria.storage.get("runs:" .. id) or {}
end

-- The runs whoever is held to the project `held` may read: a run is of the project its session
-- is in, and stays there when its task moves. The user, held to none, reads all.
function R.seen(id, held)
	local out = {}
	for _, row in R.rows(id) do
		if not held or row.project == held then
			table.insert(out, row)
		end
	end
	return out
end

function R.find(id, once)
	return (find(R.rows(id), once))
end

function R.said(id, once)
	return (nutria.storage.get("said:" .. id) or {})[once]
end

-- What the history of a task takes, kept beside it so that making room reads no history.
local function measure(id, rows, said)
	local summaries, oldest = 0, nil
	for _, row in rows do
		local text = said[row.once]
		if text then
			summaries += Store.size(text) + #row.once + 4
			oldest = math.min(oldest or row.at, row.at)
		end
	end
	local size = { rows = #json.encode(rows), said = summaries, oldest = oldest }
	Store.update("sizes", function(sizes)
		sizes = sizes or {}
		sizes.history = sizes.history or {}
		sizes.history[id] = size
		return sizes
	end)
end

-- Changes the run `once` of a task with `change`, given it or nothing when there is none;
-- nothing back leaves it. A new one goes first, and the 51st goes with its summary.
function R.put(id, once, change)
	local gone
	local rows = Store.update("runs:" .. id, function(rows)
		rows = rows or {}
		gone = {}
		local old, i = find(rows, once)
		local row = change(old)
		if not row then
			return nil
		end
		row.once = once
		if i then
			rows[i] = row
		else
			table.insert(rows, 1, row)
		end
		while #rows > R.KEPT do
			table.insert(gone, table.remove(rows).once)
		end
		return rows
	end)
	if not rows then
		return false
	end
	local said = nutria.storage.get("said:" .. id) or {}
	if #gone > 0 then
		said = Store.update("said:" .. id, function(kept)
			for _, one in gone do
				if kept then
					kept[one] = nil
				end
			end
			return kept
		end) or {}
	end
	measure(id, rows, said)
	return true
end

function R.drop(id, once)
	Store.update("runs:" .. id, function(rows)
		local _, i = find(rows or {}, once)
		if not i then
			return nil
		end
		table.remove(rows, i)
		return rows
	end)
end

-- Takes `need` bytes of summaries from the task whose oldest is the oldest of all, up to where
-- another's is older.
local function free_from(id, need, until_at)
	local rows = R.rows(id)
	local dropped = {}
	local said = Store.update("said:" .. id, function(said)
		said = said or {}
		dropped = {}
		local freed = 0
		for i = #rows, 1, -1 do
			local row = rows[i]
			local text = said[row.once]
			if text then
				if freed >= need or (until_at and row.at > until_at) then
					break
				end
				freed += Store.size(text) + #row.once + 4
				said[row.once] = nil
				dropped[row.once] = true
			end
		end
		return said
	end)
	rows = Store.update("runs:" .. id, function(now)
		for _, row in now or {} do
			if dropped[row.once] then
				row.cut = true
			end
		end
		return now
	end) or {}
	measure(id, rows, said)
end

function R.unsay(id, once)
	Store.update("said:" .. id, function(said)
		if not said or not said[once] then
			return nil
		end
		said[once] = nil
		return said
	end)
end

local function room_for(bytes)
	-- Each turn frees something, and the summaries are 10,000 at most.
	for _ = 1, 10000 do
		local sizes = nutria.storage.get("sizes") or {}
		local total, first, second = 0, nil, nil
		for id, size in sizes.history or {} do
			total += size.rows + size.said
			if size.oldest then
				if not first or size.oldest < first.at then
					first, second = { id = id, at = size.oldest }, first
				elseif not second or size.oldest < second.at then
					second = { id = id, at = size.oldest }
				end
			end
		end
		if total + bytes <= HISTORY_BYTES or not first then
			return
		end
		free_from(first.id, total + bytes - HISTORY_BYTES, second and second.at)
	end
end

-- Keeps what the run `once` said, its end already written.
function R.say(id, once, text)
	text = Text.first_chars(Text.trimmed(text), SAID_CHARS)
	if text == "" or not R.find(id, once) then
		return
	end
	room_for(Store.size(text) + #once + 4)
	local kept = pcall(Store.update, "said:" .. id, function(said)
		said = said or {}
		said[once] = text
		return said
	end)
	-- What was refused is a summary, never the end it was of.
	R.put(id, once, function(row)
		if row then
			row.cut = if kept then nil else true
		end
		return row
	end)
end

return R
