-- The ids an issue or a comment is made with.

-- A new uuid v4: the id a new issue's form gives the issue, so a creation sent again after its
-- answer was lost is known by it.
local function new_id()
	local made = (nutria.storage.get("ids_made") or 0) + 1
	nutria.storage.set("ids_made", made)
	local hex = function(n)
		local out = {}
		for _ = 1, n do
			table.insert(out, string.format("%x", math.random(0, 15)))
		end
		return table.concat(out)
	end
	-- What tells two forms apart past chance: when, and how many came before.
	local stamp = string.format("%08x", (os.time() + made) % 0x100000000)
	local variant = string.format("%x", 8 + math.random(0, 3))
	return `{stamp}-{hex(4)}-4{hex(3)}-{variant}{hex(3)}-{hex(12)}`
end

return {
	new_id = new_id,
}
