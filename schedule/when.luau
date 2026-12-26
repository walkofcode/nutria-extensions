-- When a task runs. Nothing here reads a clock: each function is given the moment, and a zone
-- to read it in, `{ at = seconds -> parts, of = parts -> { seconds, kind } }`, as `nutria.time`
-- has them. A moment is in seconds since the epoch.
--
-- A `when` is one field with a kind, so another kind can come without touching what is kept:
--   { kind = "days", days = { "mon", … } or nothing for all, at = { "08:00", … } }
--   { kind = "every", hours = 4, first = "08:00", from = <the moment it counts from> }
--   { kind = "month", day = 31, at = "08:00" }
--   { kind = "once", date = "2026-12-31", at = "08:00" }

local Text = require("./lib/text")
local pair = require("./lib/words").pair

local W = {}

W.DAYS = { "mon", "tue", "wed", "thu", "fri", "sat", "sun" }

local DAY = 86400

-- A date as a count of days, and back. Dates are counted in UTC, which has no odd days.
local function number_of(date)
	local seconds = Text.seconds(date .. "T00:00:00")
	return seconds and seconds // DAY
end

local function date_of(number)
	return os.date("!%Y-%m-%d", number * DAY)
end

local function weekday(number)
	return W.DAYS[(number + 3) % 7 + 1]
end

local function day_of(zone, moment)
	local p = zone.at(moment)
	return number_of(string.format("%04d-%02d-%02d", p.year, p.month, p.day))
end

-- The moment of an hour of a day. Nutria gives the first of an hour that comes twice, and the
-- next that exists for one that doesn't.
local function moment(zone, date, at)
	local year, month, day = string.match(date, "^(%d+)-(%d+)-(%d+)$")
	local hour, minute = string.match(at, "^(%d+):(%d+)$")
	return zone.of({
		year = tonumber(year),
		month = tonumber(month),
		day = tonumber(day),
		hour = tonumber(hour),
		minute = tonumber(minute),
	}).seconds
end

local function days_in(year, month)
	local next_month = if month == 12
		then string.format("%04d-01-01", year + 1)
		else string.format("%04d-%02d-01", year, month + 1)
	return number_of(next_month) - number_of(string.format("%04d-%02d-01", year, month))
end

-- The day a monthly task has in the month `ahead` of the one `moment` is in: the last one when
-- the month is shorter.
local function month_date(when, zone, at, ahead)
	local p = zone.at(at)
	local months = p.year * 12 + p.month - 1 + ahead
	local year, month = months // 12, months % 12 + 1
	return string.format("%04d-%02d-%02d", year, month, math.min(when.day, days_in(year, month)))
end

-- The occasions on the dates that `date_at(n)` gives for n = 0, 1, …, the first of them that
-- `fits`, and of that date the one `better` than the others.
local function search(zone, times, count, date_at, fits, better)
	for n = 0, count do
		local date = date_at(n)
		local best, label
		for _, at in if date then times else {} do
			local found = moment(zone, date, at)
			if fits(found) and (not best or better(found, best)) then
				best, label = found, date .. " " .. at
			end
		end
		if best then
			return best, label
		end
	end
	return nil
end

local function find(when, from, zone, direction, fits, better)
	if when.kind == "once" then
		local found = moment(zone, when.date, when.at)
		if fits(found) then
			return found, when.date .. " " .. when.at
		end
		return nil
	elseif when.kind == "month" then
		return search(zone, { when.at }, 2, function(n)
			return month_date(when, zone, from, n * direction)
		end, fits, better)
	end
	local listed = {}
	for _, day in when.days or W.DAYS do
		listed[day] = true
	end
	local start = day_of(zone, from)
	return search(zone, when.at, 8, function(n)
		local number = start + n * direction
		return listed[weekday(number)] and date_of(number)
	end, fits, better)
end

-- The last occasion after `after` and up to `upto`, however many there were, and the date and
-- hour it was for: a laptop that changed zone meets the same date and hour twice.
function W.last(when, after, upto, zone)
	if when.kind == "every" then
		local step = when.hours * 3600
		local n = (upto - when.from) // step
		local found = when.from + n * step
		if n < 0 or found <= after then
			return nil
		end
		return found, tostring(found)
	end
	local found, label = find(when, upto, zone, -1, function(m)
		return m <= upto
	end, function(a, b)
		return a > b
	end)
	if found and found > after then
		return found, label
	end
	return nil
end

-- The first occasion after `after`; nothing when none is left.
function W.next(when, after, zone)
	if when.kind == "every" then
		local step = when.hours * 3600
		local n = math.max(0, (after - when.from) // step + 1)
		local found = when.from + n * step
		return found, tostring(found)
	end
	return find(when, after, zone, 1, function(m)
		return m > after
	end, function(a, b)
		return a < b
	end)
end

local function hour(text)
	if type(text) ~= "string" then
		return nil
	end
	local h, m = string.match(Text.trimmed(text), "^(%d%d?):(%d%d)$")
	h, m = tonumber(h), tonumber(m)
	if not h or h > 23 or m > 59 then
		return nil
	end
	return string.format("%02d:%02d", h, m)
end

local BAD_HOUR = pair("Write each hour as 08:00.", "Escribe cada hora como 08:00.")

local function whole(value, least, most)
	local n = tonumber(value)
	return n and n == math.floor(n) and n >= least and n <= most and n or nil
end

-- What a person or an agent gave, as it is kept, or nothing and why. `now` says whether a
-- date is past, and is what "every so many hours" counts from.
function W.checked(given, now, zone)
	if type(given) ~= "table" then
		return nil, pair("Say when it runs.", "Indica cuándo se ejecuta.")
	end
	if given.kind == "days" then
		local wanted, listed = {}, {}
		for _, day in if type(given.days) == "table" then given.days else {} do
			if not table.find(W.DAYS, day) then
				return nil, pair("The days are mon, tue, wed, thu, fri, sat and sun.",
					"Los días son mon, tue, wed, thu, fri, sat y sun.")
			end
			wanted[day] = true
		end
		for _, day in W.DAYS do
			if wanted[day] then
				table.insert(listed, day)
			end
		end
		local seen, at = {}, {}
		for _, one in if type(given.at) == "table" then given.at else { given.at } do
			local read = hour(one)
			if not read then
				return nil, BAD_HOUR
			end
			if not seen[read] then
				seen[read] = true
				table.insert(at, read)
			end
		end
		if #at == 0 or #at > 24 then
			return nil, pair("Give it between 1 and 24 hours of the day.", "Indica entre 1 y 24 horas del día.")
		end
		table.sort(at)
		return { kind = "days", days = if #listed > 0 and #listed < 7 then listed else nil, at = at }
	elseif given.kind == "every" then
		local hours = whole(given.hours, 1, 168)
		if not hours then
			return nil, pair("It can run every 1 to 168 hours.", "Puede ejecutarse cada 1 a 168 horas.")
		end
		local first = hour(given.first or "00:00")
		if not first then
			return nil, BAD_HOUR
		end
		return { kind = "every", hours = hours, first = first, from = moment(zone, date_of(day_of(zone, now)), first) }
	elseif given.kind == "month" then
		local day, at = whole(given.day, 1, 31), hour(given.at)
		if not day then
			return nil, pair("The day of the month is 1 to 31.", "El día del mes va de 1 a 31.")
		elseif not at then
			return nil, BAD_HOUR
		end
		return { kind = "month", day = day, at = at }
	elseif given.kind == "once" then
		local at = hour(given.at)
		local y, m, d = string.match(tostring(given.date), "^(%d%d%d%d)-(%d%d)-(%d%d)$")
		y, m, d = tonumber(y), tonumber(m), tonumber(d)
		if not y or y < 2000 or m < 1 or m > 12 or d < 1 or d > days_in(y, m) then
			return nil, pair("Write the date as 2030-01-31.", "Escribe la fecha como 2030-01-31.")
		elseif not at then
			return nil, BAD_HOUR
		end
		if moment(zone, given.date, at) <= now then
			return nil, pair("That moment has passed.", "Ese momento ya pasó.")
		end
		return { kind = "once", date = given.date, at = at }
	end
	return nil, pair("It runs by days, every so many hours, by month or once.",
		"Se ejecuta por días, cada cierto número de horas, por mes o una vez.")
end

-- Whether two are the same to whoever wrote them: what one counts from is ours.
function W.same(a, b)
	if a.kind ~= b.kind or a.day ~= b.day or a.date ~= b.date or a.hours ~= b.hours or a.first ~= b.first then
		return false
	end
	local function words(list)
		return if type(list) == "table" then table.concat(list, " ") else list or ""
	end
	return words(a.at) == words(b.at) and words(a.days) == words(b.days)
end

return W
