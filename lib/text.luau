-- Text cut and read.

-- Seconds since the epoch of a UTC time in ISO 8601 (`2026-11-18T11:06:40.000Z`), its fraction
-- left out; nothing for any other text.
local function seconds(iso)
	local y, m, d, h, mi, s = string.match(iso or "", "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	if not y then
		return nil
	end
	y, m, d = tonumber(y), tonumber(m), tonumber(d)
	-- Days from the civil date (Howard Hinnant's algorithm).
	if m <= 2 then
		y -= 1
		m += 9
	else
		m -= 3
	end
	local era = y // 400
	local yoe = y - era * 400
	local doy = (153 * m + 2) // 5 + d - 1
	local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
	local days = era * 146097 + doe - 719468
	return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(s)
end

-- The first `bytes` of `text`, cut on a character's start, and whether it was cut.
local function first_bytes(text, bytes)
	if type(text) ~= "string" then
		return nil, false
	end
	if #text <= bytes then
		return text, false
	end
	-- The byte after the cut is a character's first, or the cut goes back to the one it is in.
	local at = bytes + 1
	while at > 1 do
		local b = string.byte(text, at)
		if b < 0x80 or b >= 0xC0 then
			break
		end
		at -= 1
	end
	return string.sub(text, 1, at - 1), true
end

-- The first `n` characters of `text`.
local function first_chars(text, n)
	local cut = utf8.offset(text, n + 1)
	return if cut then string.sub(text, 1, cut - 1) else text
end

-- `text` with the white space around it left out.
local function trimmed(text)
	return string.match(if type(text) == "string" then text else "", "^%s*(.-)%s*$")
end

return {
	seconds = seconds,
	first_bytes = first_bytes,
	first_chars = first_chars,
	trimmed = trimmed,
}
