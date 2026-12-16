-- JSON as Linear's API speaks it.

local json = require("../json")

return {
	["what is read is written back the same"] = function(t)
		for _, text in {
			"[]",
			'{"a":[1,2.5,-3],"b":{"c":true,"d":"x"}}',
			'"a \\"quoted\\" line\\nand \\\\ more"',
			'["ñ","€","😀"]',
			"9007199254740991",
		} do
			t.equal(json.encode(json.decode(text)), if text == "[]" then "{}" else text)
		end
	end,
	["escapes are read as the characters they name"] = function(t)
		t.equal(json.decode('"\\u00f1 \\ud83d\\ude00 \\/ \\t"'), "ñ 😀 / \t")
	end,
	["a null is absent when read, and sent when asked for"] = function(t)
		t.equal(json.decode('{"a":null,"b":1}').a, nil)
		t.equal(json.encode({ assigneeId = json.null }), '{"assigneeId":null}')
	end,
	["what isn't JSON fails"] = function(t)
		for _, text in { "", "{", '{"a":}', "[1,]", "nul", '"open', "1 2" } do
			t.fails(json.decode, text)
		end
	end,
	["the start of a long string is read without its end"] = function(t)
		t.equal(json.decode_string_start('one\\ntwo","more":1'), "one\ntwo")
		t.equal(json.decode_string_start("cut \\u00"), "cut ")
	end,
}
