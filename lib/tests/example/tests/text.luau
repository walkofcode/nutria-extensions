-- Text cut and read.

local Text = require("../lib/text")

return {
	["the first bytes end where a character does"] = function(t)
		local function first(text, bytes)
			local cut, was = Text.first_bytes(text, bytes)
			return { cut or "none", was }
		end
		t.equal(first("abc", 3), { "abc", false })
		t.equal(first("abcd", 3), { "abc", true })
		t.equal(first("añb", 2), { "a", true })
		t.equal(first("a😀b", 4), { "a", true })
		t.equal(first("a😀b", 5), { "a😀", true })
		t.equal(first(nil, 5), { "none", false })
	end,
	["the first characters are counted as characters"] = function(t)
		t.equal(Text.first_chars("año nuevo", 3), "año")
		t.equal(Text.first_chars("😀😀", 2), "😀😀")
		t.equal(Text.first_chars("", 2), "")
	end,
	["the white space around a text is left out"] = function(t)
		t.equal(Text.trimmed(" \n one  two\t"), "one  two")
		t.equal(Text.trimmed("  "), "")
		t.equal(Text.trimmed(nil), "")
	end,
	["a time is read as seconds since the epoch"] = function(t)
		t.equal(Text.seconds("1970-01-01T00:00:00Z"), 0)
		t.equal(Text.seconds("2024-02-29T12:30:15.250Z"), 1709209815)
		t.equal(Text.seconds("2026-01-02T10:00:02.000Z"), 1767348002)
		t.equal(Text.seconds("yesterday"), nil)
		t.equal(Text.seconds(nil), nil)
	end,
}
