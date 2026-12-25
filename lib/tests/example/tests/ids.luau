-- Ids an extension makes.

local FORM = "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-4%x%x%x%-[89ab]%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"

return {
	["each id is a uuid v4 of its own"] = function(t)
		local ext = t.start()
		local seen = {}
		for n = 1, 20 do
			local id = ext.run("add", { text = "A note" })
			t.ok(string.match(id, FORM), id)
			t.equal(seen[id], nil)
			seen[id] = true
			t.equal(ext.storage().ids_made, n)
		end
	end,
}
