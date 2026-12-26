-- The machine's clock and zone, read once for each handler and passed on: what decides anything
-- is given the moment, so a test says which one it is.

local C = {}

-- What one handler reads the time with. The same question is asked of Nutria once.
function C.over(now, at, of)
	local ats, ofs = {}, {}
	return {
		now = now,
		at = function(seconds)
			ats[seconds] = ats[seconds] or at(seconds)
			return ats[seconds]
		end,
		of = function(p)
			local key = `{p.year}-{p.month}-{p.day} {p.hour}:{p.minute}`
			ofs[key] = ofs[key] or of(p)
			return ofs[key]
		end,
	}
end

function C.read()
	return C.over(os.time(), nutria.time.at, nutria.time.of)
end

-- What tells that the zone, or its offset, is another: each next run is worked out again.
function C.zone_tag(clock)
	local p = clock.at(clock.now)
	return `{p.zone} {p.offset}`
end

return C
