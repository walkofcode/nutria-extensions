-- JSON as Linear's API speaks it, since Luau has none: text read into values, values written as
-- text. A null reads as nil, so a field Linear answers null is absent. A table with items 1..n
-- is written as an array, any other as an object (an empty one as {}), its keys in order.

local json = {}

-- A value written as `null`: a table key whose value is nil is no key at all, so a field to
-- send as null holds this.
json.null = setmetatable({}, {
	__tostring = function()
		return "null"
	end,
})

local ESCAPES = {
	['"'] = '\\"',
	["\\"] = "\\\\",
	["\b"] = "\\b",
	["\f"] = "\\f",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

local UNESCAPES = {
	['"'] = '"',
	["\\"] = "\\",
	["/"] = "/",
	b = "\b",
	f = "\f",
	n = "\n",
	r = "\r",
	t = "\t",
}

local function write_string(s, out)
	local escaped = string.gsub(s, '[%c"\\]', function(c)
		return ESCAPES[c] or string.format("\\u%04x", string.byte(c))
	end)
	table.insert(out, '"' .. escaped .. '"')
end

local function write(value, out)
	local kind = type(value)
	if kind == "string" then
		write_string(value, out)
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			error("JSON has no " .. tostring(value), 0)
		end
		if value == math.floor(value) and math.abs(value) < 2 ^ 53 then
			table.insert(out, string.format("%d", value))
		else
			table.insert(out, string.format("%.17g", value))
		end
	elseif kind == "boolean" then
		table.insert(out, tostring(value))
	elseif kind == "nil" or value == json.null then
		table.insert(out, "null")
	elseif kind == "table" then
		local n = #value
		if n > 0 then
			table.insert(out, "[")
			for i = 1, n do
				if i > 1 then
					table.insert(out, ",")
				end
				write(value[i], out)
			end
			table.insert(out, "]")
			return
		end
		local keys = {}
		for key in value do
			if type(key) ~= "string" then
				error("a JSON object's keys are strings, not " .. type(key), 0)
			end
			table.insert(keys, key)
		end
		table.sort(keys)
		table.insert(out, "{")
		for i, key in keys do
			if i > 1 then
				table.insert(out, ",")
			end
			write_string(key, out)
			table.insert(out, ":")
			write(value[key], out)
		end
		table.insert(out, "}")
	else
		error("JSON can't hold a " .. kind, 0)
	end
end

-- `value` as JSON text.
function json.encode(value)
	local out = {}
	write(value, out)
	return table.concat(out)
end

local function wrong(at, what)
	error(string.format("not JSON at byte %d: %s", at, what), 0)
end

-- Where the next character that isn't white space is, from `at`.
local function skip(text, at)
	return string.find(text, "[^ \t\r\n]", at) or #text + 1
end

local read

-- `text` with each escaped backslash and escaped quote replaced by bytes no UTF-8 text holds,
-- byte for byte, so that every quote left in it opens or closes a string, and a string's end
-- is one `find`. Replacing in C keeps a text of many escapes fast to read.
local function mask(text)
	local masked = string.gsub(text, "\\\\", "\255\255")
	return (string.gsub(masked, '\\"', "\255\254"))
end

-- What a `\u` escape's four hex digits read as, kept once read: a surrogate left alone is no
-- character, and reads as the replacement character.
local UNITS = setmetatable({}, {
	__index = function(units, hex)
		local code = tonumber(hex, 16)
		if code >= 0xD800 and code <= 0xDFFF then
			code = 0xFFFD
		end
		local char = utf8.char(code)
		units[hex] = char
		return char
	end,
})

-- A character beyond the basic plane, written as a surrogate pair.
local function pair(high, low)
	local code = 0x10000 + (tonumber(high, 16) - 0xD800) * 0x400 + (tonumber(low, 16) - 0xDC00)
	return utf8.char(code)
end

-- The characters `raw`, a string's body as written (`at` where it starts), stands for. Each
-- kind of escape is one pass in C; the escaped backslashes wait under a byte no escape makes,
-- so no pass reads a backslash another made.
local function unescape(raw, at)
	raw = string.gsub(raw, "\\\\", "\255")
	raw = string.gsub(raw, "\\([^u])", UNESCAPES)
	raw = string.gsub(raw, "\\u([dD][89abAB]%x%x)\\u([dD][c-fC-F]%x%x)", pair)
	local _, escapes = string.gsub(raw, "\\", "\\")
	local _, units = string.gsub(raw, "\\u%x%x%x%x", "%0")
	if escapes ~= units then
		wrong(at, "an unknown escape")
	end
	raw = string.gsub(raw, "\\u(%x%x%x%x)", UNITS)
	return (string.gsub(raw, "\255", "\\"))
end

-- The mask (`mask`) of the text `json.decode` is reading, while it reads it.
local masked = ""

-- The string whose opening quote is at `at`, and where what follows it starts.
local function read_string(text, at)
	local close = string.find(masked, '"', at + 1, true)
	if not close then
		wrong(at, "a string that doesn't end")
	end
	local raw = string.sub(text, at + 1, close - 1)
	if not string.find(raw, "\\", 1, true) then
		return raw, close + 1
	end
	return unescape(raw, at), close + 1
end

local LITERALS = { ["true"] = true, ["false"] = false }

-- The value that starts at `at`, and where what follows it starts.
function read(text, at)
	at = skip(text, at)
	local c = string.sub(text, at, at)
	if c == "{" then
		local object = {}
		at = skip(text, at + 1)
		if string.sub(text, at, at) == "}" then
			return object, at + 1
		end
		while true do
			if string.sub(text, at, at) ~= '"' then
				wrong(at, "an object's key that isn't a string")
			end
			local key
			key, at = read_string(text, at)
			at = skip(text, at)
			if string.sub(text, at, at) ~= ":" then
				wrong(at, "a key with no colon after it")
			end
			object[key], at = read(text, at + 1)
			at = skip(text, at)
			local sep = string.sub(text, at, at)
			if sep == "}" then
				return object, at + 1
			elseif sep ~= "," then
				wrong(at, "an object that doesn't go on or end")
			end
			at = skip(text, at + 1)
		end
	elseif c == "[" then
		local array = {}
		at = skip(text, at + 1)
		if string.sub(text, at, at) == "]" then
			return array, at + 1
		end
		local n = 0
		while true do
			n += 1
			array[n], at = read(text, at)
			at = skip(text, at)
			local sep = string.sub(text, at, at)
			if sep == "]" then
				return array, at + 1
			elseif sep ~= "," then
				wrong(at, "an array that doesn't go on or end")
			end
			at += 1
		end
	elseif c == '"' then
		return read_string(text, at)
	end
	local word = string.match(text, "^%a+", at)
	if word == "null" then
		return nil, at + 4
	elseif word and LITERALS[word] ~= nil then
		return LITERALS[word], at + #word
	end
	local number = string.match(text, "^-?%d+%.?%d*[eE]?[-+]?%d*", at)
	local value = number and tonumber(number)
	if value == nil then
		wrong(at, "no value")
	end
	return value, at + #number
end

-- The value `text` holds; an error when it holds anything else after it.
function json.decode(text)
	masked = mask(text)
	local read_ok, value, at = pcall(read, text, 1)
	masked = ""
	if not read_ok then
		error(value, 0)
	end
	if skip(text, at) <= #text then
		wrong(at, "more after the value")
	end
	return value
end

-- The characters at the start of a string's body `raw` as written, which may be cut anywhere:
-- up to its closing quote, if it holds one, and leaving out an escape or a character cut short.
function json.decode_string_start(raw)
	local body_mask = mask(raw)
	local close = string.find(body_mask, '"', 1, true)
	if close then
		raw, body_mask = string.sub(raw, 1, close - 1), string.sub(body_mask, 1, close - 1)
	end
	-- An escape cut short: a backslash in the last six bytes whose escape doesn't fit.
	for at = #body_mask, math.max(1, #body_mask - 5), -1 do
		if string.byte(body_mask, at) == 92 then
			local whole = if string.sub(body_mask, at + 1, at + 1) == "u" then at + 5 else at + 1
			if whole > #body_mask then
				raw = string.sub(raw, 1, at - 1)
			end
			break
		end
	end
	local text = unescape(raw, 1)
	-- A character cut short, at most three bytes of it.
	for _ = 1, 3 do
		if utf8.len(text) then
			break
		end
		text = string.sub(text, 1, -2)
	end
	return text
end

return json
