-- Words in the two languages Nutria speaks.

local pair = require("../lib/words").pair

return {
	["a pair holds both languages"] = function(t)
		t.equal(pair("Save", "Guardar"), { en = "Save", es = "Guardar" })
	end,
}
