local world = require("./_world")
return {
	["a description of over 8 KiB is edited and saved whole"] = function(t)
		local text = string.rep("Línea con \"comillas\".\n", 3000)
		local linear = world.linear({ world.issue(1, { description = text }) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local form = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1]
		t.equal(form.children[2].input, { kind = "textarea", value = text })
		linear.asked = {}
		ext.run("save_fields", { args = form.submit.args, values = { description = text .. "Fin.\n" } })
		t.equal(linear.asked[1].variables.input, { description = text .. "Fin.\n" })
	end,
	["a description that would not fit in the form opens in Linear"] = function(t)
		-- The first fits in an answer and not twice in a tree; the second in neither.
		for _, text in { string.rep("é", 64500), string.rep("x", 300000) } do
			local linear = world.linear({ world.issue(1, { description = text }) })
			local ext = world.start(t, linear)
			ext.run("sync", {})
			local form = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1]
			t.equal(form.submit.args.was.description, nil)
			t.equal(form.submit.args.was.title, "Example issue 1")
			t.equal(form.children[2].title.en, "This description is too long to edit here.")
			t.equal(form.children[3].action.url, linear.issues[1].url)
		end
	end,
	["each form's button says what it does"] = function(t)
		local ext = world.start(t, world.linear({ world.issue(1) }))
		ext.run("sync", {})
		local save = { en = "Save", es = "Guardar" }
		for handler, args in {
			fields = { issue = "i-1" }, compose = { issue = "i-1" }, new_issue = { team = "t-eng" },
			link_form = { issue = "i-1" },
		} do
			t.equal(ext.run(handler, { args = args }).tree.children[1].submit_title, save, handler)
		end
		for _, child in ext.run("open", { args = { issue = "i-1" } }).tree.children do
			if child.t == "form" then t.equal(child.submit_title, save, child.key) end
		end
		local list = ext.run("filter", { values = {} }).tree
		for _, child in list.children do
			if child.t == "form" then t.equal(child.submit_title, { en = "Search", es = "Buscar" }) end
		end
	end,
	["save only changed fields and reject invalid estimates"] = function(t)
		local linear = world.linear({ world.issue(1, { description = "Keep", estimate = 1 }) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local args = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1].submit.args
		local input = { args = args, values = { estimate = "bad" } }
		t.contains(ext.run("save_fields", input).notice, "whole number")
		linear.asked = {}
		input.values = { title = "Test", estimate = "3", description = "Keep", addedLabelIds = "label",
			dueDate = "2027-01-02", projectId = "p", cycleId = "c" }
		t.equal(ext.run("save_fields", input).notice, "Saved fields")
		t.equal(linear.asked[1].variables.input, { title = "Test", estimate = 3, addedLabelIds = { "label" },
			dueDate = "2027-01-02", projectId = "p", cycleId = "c" })
		input.values = { projectMilestoneId = "m", description = "New" }
		linear.asked = {}
		ext.run("save_fields", input)
		t.equal(linear.asked[1].variables.input, { projectMilestoneId = "m", description = "New" })
	end,
	["who is signed in stays in both languages after a change"] = function(t)
		local linear = world.linear({ world.issue(1) })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local args = ext.run("fields", { args = { issue = "i-1" } }).tree.children[1].submit.args
		t.equal(ext.run("save_fields", { args = args, values = { title = "Test" } }).notice, "Saved fields")
		local says = ext.published("linear/issue").children[1].title
		t.equal(says, { en = "Signed in as Sam Example", es = "Sesión iniciada como Sam Example" })
	end,
}
