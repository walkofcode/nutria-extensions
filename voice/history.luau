local Text = require("./lib/text")
local db = nutria.storage
local H = {}

function H.destination(project)
	for _, d in nutria.projects() do
		if d.enabled and d.project == project then return d.id end
	end
	error("Voice is unavailable for this project", 0)
end

function H.days(project)
	local days = tonumber(nutria.settings.get("days", project))
	return if days == 0 or days == 7 or days == 90 then days else 30
end

local function prefix(dest)
	return "history:" .. dest .. ":"
end

-- A month normally fits in a single value. Split before the host's 1 MiB
-- outgoing limit, including JSON quotes and control characters.
local function size(text)
	local _, special = string.gsub(text or "", '[%c"\\]', "")
	return #(text or "") + special * 5 + 420
end

function H.keys(dest)
	local keys = {}
	local start = prefix(dest)
	for _, key in db.keys() do
		if string.sub(key, 1, #start) == start then table.insert(keys, key) end
	end
	table.sort(keys, function(a,b) return a > b end)
	return keys
end

function H.find(dest, id, created)
	local month = created and prefix(dest) .. os.date("!%Y-%m", created)
	for _, key in H.keys(dest) do
		if month and string.sub(key,1,#month) ~= month then continue end
		local page = db.get(key)
		for i, row in page.rows do
			if row.id == id then return row, page, key, i end
		end
	end
end

function H.save(page, key)
	page.bytes = 0
	page.reserve = 0
	for _, row in page.rows do
		page.bytes += size(row.text) + #(row.chat_title or "")
		if row.state == "waiting" or row.state == "working" then
			page.reserve += math.max(0, 140420 - size(row.text))
		end
	end
	if #page.rows == 0 then db.delete(key) else db.set(key, page) end
	local usage = db.get("usage") or {}
	usage[key] = if #page.rows > 0 then page.bytes else nil
	db.set("usage", usage)
end

function H.warning()
	local total = 0
	for _, bytes in db.get("usage") or {} do total += bytes end
	return total >= 0.8 * 16 * 1024 * 1024
end

function H.put(row)
	local dest = row.destination
	local old, page, key, i = H.find(dest, row.id, row.created)
	if old then
		if old.version == row.version and old.state == row.state then return end
		page.rows[i] = row
	else
		local month = prefix(dest) .. os.date("!%Y-%m", row.created)
		local n = 1
		for _, current in H.keys(dest) do
			if string.sub(current,1,#month) == month then
				n = tonumber(string.sub(current,-4))
				break
			end
		end
		repeat
			key = month .. string.format(":%04d", n)
			page = db.get(key) or { rows = {}, bytes = 0 }
			n += 1
		until page.bytes + (page.reserve or 0) + math.max(140420,size(row.text)) < 940000
		table.insert(page.rows, 1, row)
	end
	H.save(page, key)
end

function H.page(dest, query, after)
	local results = {}
	local more = after == nil
	local needle = string.lower(query or "")
	local pages = 0
	for _, key in H.keys(dest) do
		if not more and key < string.sub(after,1,#key) then more = true end
		if more or string.sub(after,1,#key) == key then
			if pages == 2 then return results, key .. "/" end
			pages += 1
			local page = db.get(key)
			for _, row in page.rows do
				local cursor = key .. "/" .. row.id
				if cursor == after or key .. "/" == after then more = true end
				if more and string.find(string.lower(row.text or ""), needle, 1, true) then
					if #results == 20 then return results, cursor end
					local item = table.clone(row)
					item.text = Text.first_bytes(row.text or "", 100)
					table.insert(results, item)
				end
			end
		end
	end
	return results
end

return H
