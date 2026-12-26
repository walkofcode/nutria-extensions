local H = require("./history")
local Q = require("./queue")
local db = nutria.storage
local M = {}

local function removeAudio(row)
	if row.file then
		-- Returning a terminal result is idempotent, even if the device
		-- collected the text already. End a retryable failure before the file goes.
		if row.state ~= "ready" and row.state ~= "empty" then
			nutria.captures.fail(row.id, {message = Q.words.deleted.en, retry = false})
			db.delete(row.queue)
			db.delete("end:" .. row.queue .. ":" .. row.version .. ":" .. row.tries)
		end
		if pcall(nutria.files.info, row.file) then nutria.files.delete(row.file) end
		row.file = nil
		if not row.text then row.state = "deleted" end
	end
end

function M.remove(dest, args)
	assert(args.confirm == true, "Confirm deletion")
	local what = args.what
	assert(what == "project" or what == "oldest" or
		(args.id and (what == "audio" or what == "recording")), "Choose audio, recording, oldest or project")
	assert(Q.write(function()
		local keys = H.keys(dest)
		local oldest = keys[#keys] and string.sub(keys[#keys],1,-6)
		for _, key in keys do
			if what == "oldest" and string.sub(key,1,-6) ~= oldest then continue end
			local page = db.get(key)
			local changed = false
			for i = #page.rows,1,-1 do
				local row = page.rows[i]
				if what == "project" or what == "oldest" or row.id == args.id then
					removeAudio(row)
					if what ~= "audio" then table.remove(page.rows,i) end
					changed = true
				end
			end
			if changed then H.save(page,key) end
		end
	end), "Voice is busy")
end

function M.expire()
	assert(Q.write(function()
		for _, d in nutria.projects() do
			if not d.enabled then continue end
			local days = H.days(d.project)
			if days == 0 then continue end
			local before = os.time() - days * 86400
			for _, key in H.keys(d.id) do
				local page = db.get(key)
				local changed = false
				for _, row in page.rows do
					if row.file and row.created <= before and (row.state == "ready" or row.state == "empty") then
						removeAudio(row)
						changed = true
					end
				end
				if changed then H.save(page,key) end
			end
		end
	end), "Voice is busy")
end

return M
