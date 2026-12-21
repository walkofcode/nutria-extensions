local Words = require("./words")
local pair = Words.pair
local Browse = require("./browse")
local Search = require("./search")
-- The list of issues, by state, that the panel shows.

local json = require("./json")
local Issues = require("./issues")
local Text = require("./text")

local KEPT = Issues.KEPT
local short_title = Text.short_title

-- The panel's section, published machine-wide: every chat's panel shows the list.
local LIST = "linear/issue"

-- A key Linear no longer contributes: a tree left there machine-wide is taken down, so it
-- keeps none of Linear's room.
local OLD_SIDEBAR = "linear/issues"

-- The issues a section lists before the rest of it is asked for.
local SHOWN = 50

-- What a list's rows may take: within a tree's limits (256 KiB, 2,000 nodes), with room for
-- the rest of the list. Rows past it are asked for with the section's rest.
local TREE_BYTES = 200 * 1024

local TREE_NODES = 1800

-- The list's sections, by state type, in order; triage, done and canceled are left out.
local SECTIONS = {
	{ type = "started", title = pair("In progress", "En curso") },
	{ type = "unstarted", title = pair("Todo", "Por hacer") },
	{ type = "backlog", title = pair("Backlog", "Pendientes") },
}

-- Each account's tree last published, as JSON, by the account's id: one that would be the same
-- is not published again.
local shown_list = {}

-- An issue's row: pressed, it opens what `open` answers, the issue's detail.
local function row(issue)
	return {
		t = "action",
		key = issue.identifier,
		title = `{issue.identifier} · {short_title(issue.title)}`,
		action = { ["do"] = "panel.open", call = { handler = "open", args = { issue = issue.id } } },
	}
end

-- The issues kept whose state is of `kind`, newest first.
local function of_kind(issues, kind)
	local found = {}
	for _, issue in issues do
		if issue.type == kind then
			table.insert(found, issue)
		end
	end
	table.sort(found, function(a, b)
		if a.updated ~= b.updated then
			return a.updated > b.updated
		end
		return a.identifier < b.identifier
	end)
	return found
end

-- A fresh budget for a list's rows.
local function budget()
	return { bytes = TREE_BYTES, nodes = TREE_NODES }
end

-- The rows of `list` after the first `after`, `SHOWN` of them at most and as many as `room`
-- holds (taking from it), then the rest of it to ask for.
local function rows(list, kind, after, room)
	local out = {}
	local n = after
	while n < #list and n < after + SHOWN do
		local r = row(list[n + 1])
		local bytes = #json.encode(r) + 1
		if room.nodes < 1 or bytes > room.bytes then
			break
		end
		room.nodes -= 1
		room.bytes -= bytes
		table.insert(out, r)
		n += 1
	end
	if n < #list then
		table.insert(out, {
			t = "more",
			key = "more",
			title = pair(`{#list - n} more`, `{#list - n} más`),
			action = { ["do"] = "ext.call", handler = "more", args = { type = kind, after = n } },
		})
	end
	return out
end

-- Publishes the list: `account` first (who is signed in, or why no one is), then
-- until when sync waits, if it does, then `issues` by state, when given. Published only when it
-- differs from what was published last.
local function publish_list(account, wait, issues, draw_only)
	local children = { { t = "item", key = "account", title = account } }
	-- Signed in: a new issue, in a team kept.
	if issues then
		table.insert(children, {
			t = "action",
			key = "new",
			title = pair("New issue", "Nuevo issue"),
			icon = "plus",
			action = { ["do"] = "panel.open", call = { handler = "new_issue" } },
		})
	end
	if wait then
		table.insert(children, {
			t = "item",
			key = "wait",
			title = { pair("Linear asks to wait: syncing again in ", "Linear pide esperar. Nueva sincronización en "), { ["until"] = wait } },
		})
	end
	if issues then
		-- A named team Linear doesn't give this key.
		for _, team in (nutria.storage.get("missing_teams") or {}) do
			table.insert(children, {
				t = "item",
				key = `missing-{team}`,
				title = pair(`{team}: Linear has no team {team} this key can see`,
					`Esta clave no permite ver el equipo {team} en Linear`),
			})
		end
		-- A named team whose older issues went to keep yours: what is listed of it.
		local cut = nutria.storage.get("cut_teams") or {}
		local teams = {}
		for team in cut do
			table.insert(teams, team)
		end
		table.sort(teams)
		for _, team in teams do
			local listed = 0
			for _, issue in issues do
				if issue.team == team then
					listed += 1
				end
			end
			table.insert(children, {
				t = "item",
				key = `cut-{team}`,
				title = pair(`{team}: only its {listed} newest open issues are listed (Nutria keeps {KEPT} at most)`,
					`{team}: se muestran los {listed} issues abiertos más recientes (Nutria guarda hasta {KEPT})`),
			})
		end
		table.insert(children, Search.form({}))
		local groups = {}
		table.insert(children, Browse.navigation())
		local room = budget()
		for _, section in SECTIONS do
			local list = of_kind(issues, section.type)
			if #list > 0 then
				table.insert(groups, {
					t = "section",
					key = section.type,
					title = section.title,
					children = rows(list, section.type, 0, room),
				})
			end
		end
		if #groups > 0 then
			table.insert(children, Browse.groups(groups))
		else
			table.insert(children, { t = "empty", key = "none", text = pair("No issues assigned to you", "No tienes issues asignados") })
		end
	end
	local tree = { t = "list", title = "Linear", children = children }
	if draw_only then return tree end
	local text = json.encode(tree)
	local id = nutria.account().id
	-- An account removed and added again with the same name has no tree up, whatever was shown.
	if not nutria.storage.get("shown") then
		shown_list[id] = nil
		nutria.storage.set("shown", true)
	end
	if text ~= shown_list[id] then
		if shown_list[id] == nil then
			nutria.ui.publish(OLD_SIDEBAR, "machine", nil)
		end
		nutria.ui.publish(LIST, "machine", tree)
		shown_list[id] = text
	end
end

return {
	of_kind = of_kind,
	budget = budget,
	rows = rows,
	publish_list = publish_list,
}
