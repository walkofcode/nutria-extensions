-- All that is published: a way in, and a mark when something waits for the user. Any agent can
-- read what an extension publishes, in every project, so no name, number or text goes here.
-- The tasks are drawn only for the window that opened them.

local Pages = require("./lib/pages")
local pair = require("./lib/words").pair

local P = {}

-- The same in every project: what waits may be of any, and the list shows them all.
function P.tree()
	local children = {}
	if next(nutria.storage.get("marks") or {}) then
		table.insert(children, {
			t = "item",
			key = "waits",
			icon = "bell",
			tone = "warning",
			title = pair("Something here waits for you", "Algo aquí te espera"),
		})
	end
	table.insert(children, {
		t = "action",
		key = "open",
		icon = "clock",
		title = pair("Open", "Abrir"),
		action = { ["do"] = "ext.call", handler = "browse", args = { view = "list" } },
	})
	return { t = "list", title = pair("Scheduled", "Programadas"), children = children }
end

-- In each project it is on in, since a project's section draws only what is published there.
function P.publish()
	local tree = P.tree()
	for _, one in nutria.projects() do
		if one.enabled then
			-- One that was removed or turned off meanwhile has no section.
			pcall(Pages.publish, "schedule/tasks", { project = one.project }, tree)
		end
	end
end

return P
