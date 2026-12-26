local Zones = require("./_zones")
local When = require("../when")
local ny, utc = Zones.new_york, Zones.utc

local function made(t, given, now, zone)
	local when, why = When.checked(given, now or utc(2026, 1, 1), zone or ny)
	t.ok(when, why and why.en)
	return when
end

local function every_next(when, from, count, zone)
	local out = {}
	for _ = 1, count do
		from = When.next(when, from, zone or ny)
		table.insert(out, os.date("!%m-%d %H:%M", from))
	end
	return table.concat(out, " ")
end

return {
	["days of the week at several hours"] = function(t)
		local when = made(t, { kind = "days", days = { "wed", "mon" }, at = { "14:30", "8:00", "08:00" } })
		t.equal(when, { kind = "days", days = { "mon", "wed" }, at = { "08:00", "14:30" } })
		-- 1 June 2026 is a Monday, and New York is four hours behind.
		t.equal(every_next(when, utc(2026, 6, 1, 0), 5), "06-01 12:00 06-01 18:30 06-03 12:00 06-03 18:30 06-08 12:00")
		t.equal(When.last(when, utc(2026, 5, 1), utc(2026, 6, 1, 12), ny), utc(2026, 6, 1, 12))
		t.equal(When.last(when, utc(2026, 5, 1), utc(2026, 6, 1, 11, 59), ny), utc(2026, 5, 27, 18, 30))
		t.equal(When.last(when, utc(2026, 6, 1, 12), utc(2026, 6, 1, 18), ny), nil)
	end,
	["all days is no list"] = function(t)
		t.equal(made(t, { kind = "days", days = When.DAYS, at = { "08:00" } }).days, nil)
		t.equal(made(t, { kind = "days", at = "08:00" }).at, { "08:00" })
	end,
	["every so many hours counts from its first"] = function(t)
		local when = made(t, { kind = "every", hours = 5, first = "08:00" }, utc(2026, 6, 1, 15))
		t.equal(every_next(when, utc(2026, 6, 1, 15), 4), "06-01 17:00 06-01 22:00 06-02 03:00 06-02 08:00")
		t.equal(When.last(when, 0, utc(2026, 6, 1, 11), ny), nil)
		t.equal(When.last(when, 0, utc(2026, 6, 1, 23), ny), utc(2026, 6, 1, 22))
	end,
	["the 31st of a shorter month is its last day"] = function(t)
		local when = made(t, { kind = "month", day = 31, at = "08:00" })
		t.equal(every_next(when, utc(2026, 1, 1), 5), "01-31 13:00 02-28 13:00 03-31 12:00 04-30 12:00 05-31 12:00")
		t.equal(When.last(when, 0, utc(2026, 5, 2), ny), utc(2026, 4, 30, 12))
		t.equal(When.last(when, 0, utc(2026, 1, 2), ny), utc(2025, 12, 31, 13))
	end,
	["once, and never again"] = function(t)
		local when = made(t, { kind = "once", date = "2026-06-10", at = "08:00" })
		t.equal(When.next(when, 0, ny), utc(2026, 6, 10, 12))
		t.equal(When.next(when, utc(2026, 6, 10, 12), ny), nil)
		t.equal(When.last(when, 0, utc(2026, 6, 11), ny), utc(2026, 6, 10, 12))
		t.equal(When.checked({ kind = "once", date = "2025-12-31", at = "08:00" }, utc(2026, 1, 1), ny), nil)
	end,
	["an hour that does not exist runs at the next that does"] = function(t)
		local when = made(t, { kind = "days", at = { "02:30" } })
		t.equal(every_next(when, utc(2026, 3, 7, 12), 2), "03-08 07:00 03-09 06:30")
		local both = made(t, { kind = "days", at = { "02:30", "03:00" } })
		t.equal(every_next(both, utc(2026, 3, 8), 2), "03-08 07:00 03-09 06:30")
	end,
	["an hour that comes twice runs the first time"] = function(t)
		local when = made(t, { kind = "days", at = { "01:30" } })
		t.equal(every_next(when, utc(2026, 10, 31, 12), 2), "11-01 05:30 11-02 06:30")
		t.equal(When.last(when, utc(2026, 11, 1, 5, 30), utc(2026, 11, 1, 6, 30), ny), nil)
	end,
	["what is not an hour, a day or a date is refused"] = function(t)
		for _, given in {
			{ kind = "days", at = { "24:00" } },
			{ kind = "days", at = {} },
			{ kind = "days", at = { true } },
			{ kind = "days", days = { "monday" }, at = { "08:00" } },
			{ kind = "every", hours = 0 },
			{ kind = "every", hours = 1.5 },
			{ kind = "every" },
			{ kind = "month", day = 32, at = "08:00" },
			{ kind = "once", date = "2026-02-30", at = "08:00" },
			{ kind = "once", at = "08:00" },
			{ kind = "cron" },
			"08:00",
		} do
			local when, why = When.checked(given, utc(2026, 1, 1), ny)
			t.equal(when, nil)
			t.ok(why.en and why.es)
		end
	end,
}
