-- The issues kept, which of them are listed, and how many.

local Text = require("./text")

local first_kib = Text.first_kib

-- The issues kept: past this, done and canceled ones go first, then the oldest.
local KEPT = 500

-- The team keys the setting `teams` names ("ENG, OPS"), in upper case, in its order.
local function named_teams()
	local teams = {}
	local said = nutria.settings.get("teams")
	for key in string.gmatch(if type(said) == "string" then said else "", "[^%s,]+") do
		local upper = string.upper(key)
		if not table.find(teams, upper) then
			table.insert(teams, upper)
		end
	end
	return teams
end

-- What the list holds: the open issues (not done, canceled or archived) assigned to you,
-- and those of the teams named. A first pass reads them in these phases; later passes read
-- every change, which `is_listed` sorts.
local function first_phases(teams)
	return if #teams > 0 then { "mine", "teams" } else { "mine" }
end

local OPEN = { type = { nin = { "completed", "canceled" } } }

-- The filter of a page of `pass`: issues updated no later than the oldest the pass has read
-- (`before`), and after the cursor (`since`) for a later pass, or of its phase for a first one.
local function issue_filter(pass, teams)
	local updated = {}
	updated.gt = pass.since
	updated.lte = pass.before
	local filter = if next(updated) then { updatedAt = updated } else {}
	if pass.since then
		return filter
	end
	filter.state = OPEN
	if pass.phase == "teams" then
		filter.team = { key = { ["in"] = teams } }
	end
	return filter
end

local function is_listed(issue, viewer, teams)
	return not issue.archived
		and issue.type ~= "completed"
		and issue.type ~= "canceled"
		and (issue.assignee_id == viewer.id or table.find(teams, issue.team) ~= nil)
end

-- What is kept of an issue a page gave; its description is read apart (`read_descriptions`).
local function summary(node)
	local field = function(t, name)
		return if type(t) == "table" then t[name] else nil
	end
	return {
		id = node.id,
		identifier = node.identifier,
		title = node.title,
		state = field(node.state, "name"),
		state_id = field(node.state, "id"),
		type = field(node.state, "type"),
		priority = node.priorityLabel,
		priority_n = node.priority,
		assignee = field(node.assignee, "name"),
		assignee_id = field(node.assignee, "id"),
		archived = node.archivedAt ~= nil,
		team = field(node.team, "key"),
		url = node.url,
		updated = node.updatedAt,
	}
end

-- Whether two summaries say the same.
local function same(a, b)
	if not a or not b then
		return false
	end
	for _, name in {
		"identifier",
		"title",
		"state",
		"state_id",
		"type",
		"priority",
		"priority_n",
		"assignee",
		"assignee_id",
		"team",
		"url",
		"updated",
	} do
		if a[name] ~= b[name] then
			return false
		end
	end
	return true
end

-- The issues kept, by uuid: each in storage under `issue/<uuid>`, one value apiece, so none
-- nears what one value may hold; read once into memory and written as each changes.
local kept_issues = nil

local ISSUE = "issue/"

-- The issues kept, read from storage the first time.
local function issues()
	if not kept_issues then
		kept_issues = {}
		for _, key in nutria.storage.keys() do
			if string.sub(key, 1, #ISSUE) == ISSUE then
				local issue = nutria.storage.get(key)
				if type(issue) == "table" then
					kept_issues[string.sub(key, #ISSUE + 1)] = issue
				end
			end
		end
	end
	return kept_issues
end

-- Keeps `issue` (none: drops the one kept) under `id`.
local function keep_issue(id, issue)
	issues()[id] = issue
	if issue then
		nutria.storage.set(ISSUE .. id, issue)
	else
		nutria.storage.delete(ISSUE .. id)
	end
end

-- Holds the issues kept to `KEPT`. Yours come first: the named teams' others share what is
-- left, so a large team never pushes yours out. Done and canceled ones go first, then the
-- oldest; a team whose issues went is kept as cut (`cut_teams`), for the list to say.
local function cap_issues(viewer)
	local mine, others = {}, {}
	for id, issue in issues() do
		local list = if issue.assignee_id == viewer.id then mine else others
		table.insert(list, { id = id, issue = issue })
	end
	if #mine + #others <= KEPT then
		return
	end
	local closed = function(i)
		return i.type == "completed" or i.type == "canceled"
	end
	local oldest_first = function(a, b)
		if closed(a.issue) ~= closed(b.issue) then
			return closed(a.issue)
		end
		return a.issue.updated < b.issue.updated
	end
	table.sort(mine, oldest_first)
	table.sort(others, oldest_first)
	for n = 1, #mine - KEPT do
		keep_issue(mine[n].id, nil)
	end
	local room = math.max(0, KEPT - #mine)
	local cut = nutria.storage.get("cut_teams") or {}
	for n = 1, #others - room do
		cut[others[n].issue.team] = true
		keep_issue(others[n].id, nil)
	end
	nutria.storage.set("cut_teams", cut)
end

-- Drops every issue kept, and what sync has read of them, so the next reads them from the start.
local function forget_issues()
	for id in issues() do
		keep_issue(id, nil)
	end
	nutria.storage.delete("describe")
	nutria.storage.delete("describe_tries")
	nutria.storage.delete("cut_teams")
	nutria.storage.delete("cursor")
	nutria.storage.delete("pass")
end

-- Keeps `description` (as Linear gives it, or cut) for issue `id`, or that it can't be read.
local function describe(id, description, cut, unread)
	local issue = issues()[id]
	if not issue then
		return
	end
	if unread then
		issue.description, issue.description_cut = nil, false
	else
		local kept, was_cut = first_kib(description)
		issue.description, issue.description_cut = kept, cut or was_cut
	end
	issue.description_unread = unread or nil
	keep_issue(id, issue)
end

-- The issue kept whose identifier is `identifier` (`ENG-123`), if one is.
local function kept_named(identifier)
	for _, issue in issues() do
		if issue.identifier == identifier then
			return issue
		end
	end
	return nil
end

-- The issue a reference names (`linear:ENG-123`): its identifier, and the issue as kept.
local function referenced(reference)
	local said = if type(reference) == "string" then reference else ""
	local identifier = string.match(said, "^linear:(.+)$")
	return identifier, identifier and kept_named(identifier)
end

return {
	KEPT = KEPT,
	named_teams = named_teams,
	first_phases = first_phases,
	issue_filter = issue_filter,
	is_listed = is_listed,
	summary = summary,
	same = same,
	issues = issues,
	keep_issue = keep_issue,
	cap_issues = cap_issues,
	forget_issues = forget_issues,
	describe = describe,
	referenced = referenced,
}
