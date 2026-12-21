local world = require("./_world")
local json = require("../json")
return {
	["open linked issues and create links in the requested direction"] = function(t)
		local other = world.issue(2)
		local linear = world.linear({ world.issue(1, { team = { id = "team", key = "ENG" },
			parent = other, children = { nodes = { other } },
			inverseRelations = { nodes = { { type = "blocks", issue = other } } },
			relations = { nodes = { { type = "duplicate", relatedIssue = other } } },
		}), other })
		local ext = world.start(t, linear)
		ext.run("sync", {})
		local links
		for _, child in ext.run("open", { args = { issue = "i-1" } }).tree.children do
			if child.key == "links" then links = child.children end
		end
		for n, title in { "Parent", "Sub-issue", "Duplicate of", "Blocked by" } do
			t.contains(links[n].title.es, "ENG-2")
			t.contains(links[n].title.en, title)
			t.equal(links[n].action.call.args.issue, "i-2")
		end
		local forms = {}
		for n = 1, 2 do
			table.insert(forms, ext.run("link_form", { args = links[5].children[n].action.args }).tree.children[1])
		end
		linear.fail = function(op)
			if op == "IssueRelationCreate" then
				return { status = 200, body = '{"data":{"issueRelationCreate":{"success":true}}}' }
			elseif op == "IssueCreate" then
				return { status = 200, body = json.encode({ data = { issueCreate = { success = true, issue = other } } }) }
			end
		end
		local function submit(index, values)
			linear.asked = {}
			t.equal(ext.run("add_link", { args = forms[index].submit.args, values = values }).notice, "Link added")
			return linear.asked[1].variables.input
		end
		t.equal(submit(1, { title = "Child" }).parentId, "i-1")
		t.equal(submit(2, { kind = "inverse", other = "ENG-2" }),
			{ type = "blocks", issueId = "ENG-2", relatedIssueId = "i-1" })
		t.equal(submit(2, { kind = "parent", other = "ENG-2" }).parentId, "ENG-2")
	end,
}
