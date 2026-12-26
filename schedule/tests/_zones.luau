-- Zones a test reads the hour in, as `nutria.time` does: the hour that a change of clocks skips
-- gives the next that exists, and one that comes twice gives the first.

local function utc(y, m, d, h, mi)
	return os.time({ year = y, month = m, day = d, hour = h or 0, min = mi or 0, sec = 0 })
end

-- `changes` are the moments the offset changes at, in order, each with the offset after it.
local function zone(name, offset, changes)
	local Z = { name = name }
	local function offset_at(seconds)
		local now = offset
		for _, change in changes or {} do
			if seconds >= change[1] then
				now = change[2]
			end
		end
		return now
	end
	function Z.at(seconds)
		local off = offset_at(seconds)
		local p = os.date("!*t", seconds + off)
		return {
			year = p.year,
			month = p.month,
			day = p.day,
			hour = p.hour,
			minute = p.min,
			second = p.sec,
			weekday = (p.wday + 5) % 7 + 1,
			offset = off // 60,
			zone = name,
		}
	end
	function Z.of(p)
		local plain = utc(p.year, p.month, p.day, p.hour, p.minute)
		local offsets = { offset }
		for _, change in changes or {} do
			table.insert(offsets, change[2])
		end
		local first, count = nil, 0
		local seen = {}
		for _, off in offsets do
			local s = plain - off
			if not seen[s] and offset_at(s) == off then
				seen[s] = true
				count += 1
				first = math.min(first or s, s)
			end
		end
		if first then
			return { seconds = first, kind = if count > 1 then "repeated" else "normal" }
		end
		for i, change in changes do
			local before = if i == 1 then offset else changes[i - 1][2]
			if plain - before >= change[1] and plain - change[2] < change[1] then
				return { seconds = change[1], kind = "skipped" }
			end
		end
		error("no such hour")
	end
	return Z
end

local H = 3600
return {
	utc = utc,
	new_york = zone("America/New_York", -5 * H, {
		{ utc(2026, 3, 8, 7), -4 * H },
		{ utc(2026, 11, 1, 6), -5 * H },
	}),
	los_angeles = zone("America/Los_Angeles", -8 * H, {
		{ utc(2026, 3, 8, 10), -7 * H },
		{ utc(2026, 11, 1, 9), -8 * H },
	}),
	madrid = zone("Europe/Madrid", H, { { utc(2026, 3, 29, 1), 2 * H }, { utc(2026, 10, 25, 1), H } }),
	fixed = zone,
}
