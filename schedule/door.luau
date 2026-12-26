-- All that is published: a way in, and a mark when something waits for the user. Any agent can
-- read what an extension publishes, in every project, so no name, number or text goes here.
-- The tasks are drawn only for the window that opened them.

local Pages = require("./lib/pages")
local pair = require("./lib/words").pair

local P = {}

function P.publish()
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
	Pages.publish("schedule/tasks", "machine", {
		t = "list",
		title = pair("Scheduled", "Programadas"),
		children = children,
	})
end

return P
