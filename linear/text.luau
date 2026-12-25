-- What Linear gives as text, cut and read: titles, descriptions and times.

local Shared = require("./lib/text")

local first_bytes = Shared.first_bytes

-- What a description keeps: its first KiB, which a detail shows and a backup carries.
local DESCRIPTION_BYTES = 1024

-- The characters of a title a row or a detail's heading shows: Linear sets a title no limit,
-- and a node holds 8 KiB of text at most.
local TITLE_CHARS = 200

-- What a detail shows of a title longer than that, within a node's 8 KiB.
local WHOLE_TITLE_BYTES = 8000

-- Milliseconds since the epoch, to the second.
local function now_ms()
	return os.time() * 1000
end

-- The first `DESCRIPTION_BYTES` of `text`, and whether it was cut.
local function first_kib(text)
	return first_bytes(text, DESCRIPTION_BYTES)
end

-- `title` as a row or a heading shows it: its first `TITLE_CHARS` characters, and an
-- ellipsis when there are more.
local function short_title(title)
	title = if type(title) == "string" then title else ""
	local cut = utf8.offset(title, TITLE_CHARS + 1)
	return if cut then string.sub(title, 1, cut - 1) .. "…" else title
end

-- The ids `list` holds from `from` to `to`.
local function slice(list, from, to)
	local out = {}
	for n = from, math.min(to, #list) do
		table.insert(out, list[n])
	end
	return out
end

return {
	WHOLE_TITLE_BYTES = WHOLE_TITLE_BYTES,
	now_ms = now_ms,
	seconds = Shared.seconds,
	first_bytes = Shared.first_bytes,
	first_kib = first_kib,
	short_title = short_title,
	slice = slice,
	first_chars = Shared.first_chars,
	trimmed = Shared.trimmed,
}
