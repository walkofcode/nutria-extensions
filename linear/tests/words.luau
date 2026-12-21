local world = require("./_world")

-- Only the fixture's own content and the product name can be plain strings.
local literal = {
	[""] = true, Linear = true, ENG = true, Todo = true, Done = true,
	["In review"] = true, ["In progress"] = true,
	["Sam Example"] = true, ["Alex Example"] = true,
	["ENG-1 · Example issue 1"] = true, ["Keep this text"] = true,
}

local function check(t, root)
	local function words(value)
		if value == nil then return end
		if type(value) == "string" then
			t.ok(literal[value] == true, `missing translations for {value}`)
		elseif value[1] then
			for _, run in value do words(run) end
		elseif not value.since and not value["until"] then
			t.ok(type(value.en) == "string" and type(value.es) == "string", t.json(value))
		end
	end
	words(root.title)
	words(root.note)
	words(root.text)
	if root.t == "fact" then
		words(root.name)
		words(root.value)
	end
	for _, option in (root.input and root.input.options or {}) do words(option.title) end
	for _, child in (root.children or {}) do check(t, child) end
end

return {
	["the same tree carries both languages and keeps workspace data literal"] = function(t)
		local linear = world.linear({ world.issue(1, { description = "Keep this text" }) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		check(t, ext.published("linear/issue"))
		for _, handler in { "open", "compose", "fields", "link_form", "new_issue" } do
			local tree = ext.run(handler, { args = { issue = "i-1", team = "t-eng" } }).tree
			check(t, tree)
		end
		check(t, ext.run("filter", { values = {} }).tree)
	end,
}
