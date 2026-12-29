local H = require("./history")
local json = require("./lib/json")
local pair = require("./lib/words").pair
local db = nutria.storage
local Q = {}

Q.words = {
	waiting = pair("Waiting", "En espera"),
	working = pair("Transcribing", "Transcribiendo"),
	ready = pair("Ready", "Listo"),
	empty = pair("Nothing was heard", "No se oyó nada"),
	missing = pair("Install Hex on this Mac", "Instala Hex en esta Mac"),
	too_long = pair("Hex took too long", "Hex tardó demasiado"),
	interrupted = pair("Transcription stopped", "Se interrumpió la transcripción"),
	unsupported = pair("Unsupported Hex response", "Respuesta de Hex incompatible"),
	failed = pair("Hex could not transcribe this audio", "Hex no pudo transcribir este audio"),
	settings = pair("Check the Hex model and language", "Revisa el modelo y el idioma de Hex"),
	held = pair("Not transcribed after a restore", "Sin transcribir desde que se restauró una copia"),
	deleted = pair("Audio deleted", "Audio borrado"),
}

local function result(endRun)
	if endRun.ended ~= "finished" then
		return if Q.words[endRun.ended] then endRun.ended else "failed"
	end
	-- Hex ends with this code when it hears no speech.
	if endRun.code == 4 then return "empty", "" end
	if endRun.code ~= 0 then return "failed" end
	local ok, data = pcall(json.decode, endRun.stdout)
	if not ok or type(data) ~= "table" or type(data.status) ~= "string" then return "unsupported" end
	if data.status == "error" or data.status == "failed" then return "failed" end
	if type(data.text) ~= "string" or #data.text > 140000 then return "unsupported" end
	if not string.find(data.text, "%S") then return "empty", "" end
	return "ready", data.text
end

local function start(row, tag, project)
	local words, call = {}, 1
	for n, setting in { "model", "language" } do
		local word = nutria.settings.get(setting, project)
		if word and word ~= "" then
			table.insert(words, word)
			call += n
		end
	end
	return nutria.programs.start({ id = "hex", call = call, words = words,
		file = row.file, tag = tag, done = "finished" })
end

local function line()
	local keys = {}
	for _, key in db.keys() do
		if string.sub(key,1,5) == "wait:" then table.insert(keys,key) end
	end
	table.sort(keys)
	return keys
end

-- A restore can leave audio on disk that is newer than this storage. Nutria
-- holds it and tells nobody, so only the history can show it. It waits for the
-- person: what they restored may be older on purpose.
local function recover()
	for _, file in nutria.files.list() do
		if file.held and file.recording and not H.find(file.destination, file.id, file.created) then
			H.put({ id = file.recording, file = file.id, destination = file.destination,
				seconds = file.seconds, created = file.created, state = "held",
				queue = "held:" .. file.id, version = 0, tries = 0 })
		end
	end
end

-- In-flight calls are also retried here. The host answers busy until it
-- hands us their end, even after our process has restarted.
local function advance()
	-- A stop between deleting the queue entry and deleting its receipt
	-- must not leave a second copy of private text in storage.
	for _, receipt in db.keys() do
		local key, version, attempt = string.match(receipt, "^end:(wait:.*):(%d+):(%d+)$")
		if key then
			local row = db.get(key)
			if not row or row.version ~= tonumber(version) or row.tries ~= tonumber(attempt) then
				db.delete(receipt)
			end
		end
	end
	local enabled = {}
	for _, d in nutria.projects() do enabled[d.id] = d.enabled and d.project end
	for _, key in line() do
		local row = db.get(key)
		if not row or not enabled[row.destination] then continue end
		local tag = key .. ":" .. row.version .. ":" .. row.tries
		local answer = db.get("end:" .. tag)
		if answer then
			row.tries += 1
			if answer.text ~= nil or row.tries >= 3 then
				row.state = answer.state
				row.text = answer.text or row.text
				H.put(row)
				if answer.text ~= nil then
					nutria.captures.text(row.id, answer.text)
				else
					nutria.captures.fail(row.id, { message = Q.words[row.state].en, retry = true })
				end
				db.delete(key)
				db.delete("end:" .. tag)
				continue
			end
			db.set(key, row)
			db.delete("end:" .. tag)
			tag = key .. ":" .. row.version .. ":" .. row.tries
		end
		H.put(row)
		local ok, reply = pcall(start, row, tag, enabled[row.destination])
		if not ok then
			row.state = "settings"
			H.put(row)
			nutria.captures.fail(row.id, { message = Q.words.settings.en, retry = true })
			db.delete(key)
			continue
		end
		if reply == "started" then
			row.state = "working"
			db.set(key,row)
			H.put(row)
			nutria.captures.say(row.id, Q.words.working.en)
		end
		return
	end
end

-- Host calls yield. Arrivals and results write independent keys before
-- trying the single writer that folds them into monthly history.
local writing = false
function Q.write(fn)
	if writing then return false end
	writing = true
	local ok, why = pcall(fn)
	writing = false
	if not ok then error(why, 0) end
	return true
end

function Q.resume()
	Q.write(advance)
end

function Q.tick()
	Q.write(recover)
	Q.resume()
end

function Q.finished(args)
	pcall(function()
		local key, version, tries = string.match(args.tag, "^(wait:.*):(%d+):(%d+)$")
		if not key then return end
		local row = db.get(key)
		if not row or row.version ~= tonumber(version) or row.tries ~= tonumber(tries) then return end
		local state, text = result(args)
		db.set("end:" .. args.tag, {state = state, text = text})
		Q.resume()
	end)
end

local serial = 0
local function enqueue(row)
	-- Continue the line after a restart, even within the same second.
	local keys = line()
	local tail = keys[#keys]
	serial = math.max(serial, if tail then tonumber(string.match(tail,"^wait:(%d+)")) else 0) + 1
	row.queue = string.format("wait:%012d:%s", serial, row.id)
	row.state = "waiting"
	row.tries = 0
	row.version = (row.version or 0) + 1
	db.set(row.queue,row)
end

function Q.receive(row)
	if not H.find(row.destination, row.id, row.created) then
		for _, key in line() do
			local queued = db.get(key)
			if queued and queued.id == row.id then return row.id end
		end
		enqueue(row)
		Q.write(function() H.put(row) end)
	end
	Q.resume()
	return row.id
end

function Q.retry(row)
	assert(row and row.file, "No audio")
	assert(Q.write(function()
		if not db.get(row.queue) then
			enqueue(row)
			H.put(row)
		end
		advance()
	end), "Voice is busy")
end

return Q
