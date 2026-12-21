-- The sync: what changed in the issues listed since the last one, page by page.

local Account = require("./account")
local Api = require("./api")
local Issues = require("./issues")
local List = require("./list")
local Teams = require("./teams")
local Text = require("./text")
local Words = require("./words")

local account = Account.account
local refused = Account.refused
local settle = Account.settle
local ASSIGNED = Api.ASSIGNED
local ISSUES = Api.ISSUES
local NEWEST = Api.NEWEST
local VIEWER = Api.VIEWER
local ask_descriptions = Api.ask_descriptions
local cant_ask = Api.cant_ask
local description_start = Api.description_start
local graphql = Api.graphql
local wait_after = Api.wait_after
local cap_issues = Issues.cap_issues
local describe = Issues.describe
local first_phases = Issues.first_phases
local forget_issues = Issues.forget_issues
local is_listed = Issues.is_listed
local issue_filter = Issues.issue_filter
local issues = Issues.issues
local keep_issue = Issues.keep_issue
local named_teams = Issues.named_teams
local same = Issues.same
local summary = Issues.summary
local publish_list = List.publish_list
local TEAMS_KEPT = Teams.TEAMS_KEPT
local forget_teams = Teams.forget_teams
local read_teams = Teams.read_teams
local slice = Text.slice
local NO_KEY = Words.missing_key
local REFUSED = Words.refused_key
local UNREACHABLE = Words.unreachable

-- The sync job's ticks (a minute each) between two reads of the teams.
local TEAMS_EVERY = 30

-- Descriptions asked for at once, and the requests for them one sync sends.
local DESCRIBED_AT_ONCE = 10

local DESCRIBE_REQUESTS = 8

-- The times Linear may fail to give an issue's description before its detail says it can't be
-- read.
local DESCRIPTION_TRIES = 3

-- The syncs in a row a pass may fail before it starts over.
local PASS_TRIES = 5

-- Linear's own page size, and the pages one sync reads: what is left waits for the next.
local PAGE = 50

local PAGES = 4

-- One page of `pass`, for the teams named: the connection, or nil and why not; and the answer.
local function issues_page(pass, teams)
	local variables = {
		first = PAGE,
		after = pass.after,
		filter = issue_filter(pass, teams),
		orderBy = "updatedAt",
	}
	local data, why, answer
	if pass.phase == "mine" then
		data, why, answer = graphql("AssignedIssues", ASSIGNED, variables)
	else
		variables.includeArchived = pass.since ~= nil
		data, why, answer = graphql("Issues", ISSUES, variables)
	end
	local page = if pass.phase == "mine"
		then data and type(data.viewer) == "table" and data.viewer.assignedIssues
		else data and data.issues
	if data and type(page) ~= "table" then
		return nil, "unreachable", answer
	end
	return page, why, answer
end

-- A new pass: since the cursor, or, with none, a first pass from its first phase.
local function new_pass(teams)
	local since = nutria.storage.get("cursor")
	if not since or (nutria.storage.get("passes") or 0) >= 29 then
		-- Track only the bounded snapshot present at the start. New writes during
		-- a multi-tick scan must survive even if no page included them.
		local stale = {}
		for id in issues() do
			stale[id] = true
		end
		nutria.storage.delete("cut_teams")
		return { phase = first_phases(teams)[1], stale = stale }
	end
	return { since = since, phase = if since then nil else first_phases(teams)[1] }
end

-- Reads what changed in the issues since the cursor, newest first, `PAGES` pages at most. Each
-- page asks for issues updated no later than the oldest read so far, so one leaving the set
-- meanwhile skips nothing; Linear's cursor only steps past a page all updated at once. A sync
-- that can't read them all goes on from where it stopped next time, and moves the cursor to the
-- newest it saw only once it has read them all: an issue updated meanwhile is newer than that,
-- so the next one reads it. Gives the issues kept and why it stopped early, if it did.
local function read_issues(kept, set_at, teams)
	local kept_now = issues()
	local pass = nutria.storage.get("pass") or new_pass(teams)
	local describe = nutria.storage.get("describe") or {}
	local changed = false
	local stopped = nil
	if not pass.since and pass.start == nil then
		local data, why, answer = graphql("NewestChange", NEWEST, {
			first = 1,
			orderBy = "updatedAt",
			includeArchived = true,
		})
		local nodes = data and type(data.issues) == "table" and data.issues.nodes
		if why == "refused" then
			refused(kept, set_at)
			return nil, why
		elseif type(nodes) ~= "table" then
			if why == "limited" then
				nutria.storage.set("wait", wait_after(answer, true))
			end
			return issues(), why or "unreachable"
		end
		-- An empty workspace: the pass leaves the newest it reads, if any.
		pass.start = nodes[1] and nodes[1].updatedAt or false
	end
	for _ = 1, PAGES do
		local page, why, answer = issues_page(pass, teams)
		if why == "refused" then
			-- What this sync kept waits for its descriptions, and the pass goes on, once a key
			-- is taken again.
			nutria.storage.set("describe", describe)
			nutria.storage.set("pass", pass)
			refused(kept, set_at)
			return nil, why
		elseif why == "limited" then
			nutria.storage.set("wait", wait_after(answer, true))
			stopped = why
			break
		elseif not page then
			stopped = why
			-- A pass that keeps failing starts over rather than ask for the same page forever.
			pass.failures = (pass.failures or 0) + 1
			if pass.failures >= PASS_TRIES then
				nutria.storage.delete("pass")
				pass = nil
			end
			break
		end
		pass.failures = nil
		-- What writes kept since, read now: a page Linear answered before a write may reach
		-- here after it.
		local written = nutria.storage.get("written") or {}
		for _, node in (if type(page.nodes) == "table" then page.nodes else {}) do
			local issue = summary(node)
			if pass.stale and issue.id then
				pass.stale[issue.id] = nil
			end
			local kept_here = issue.id and kept_now[issue.id]
			local here = if kept_here then kept_here.updated else written[issue.id or ""]
			if not issue.id then
				continue
			elseif here and issue.updated and here > issue.updated then
				-- Older than what a write kept here: the newer is kept, and the page still
				-- counts for the cursor.
			elseif not is_listed(issue, kept, teams) then
				if kept_now[issue.id] then
					keep_issue(issue.id, nil)
					changed = true
				end
			elseif not same(kept_now[issue.id], issue) then
				local was = kept_now[issue.id]
				if was then
					issue.description, issue.description_cut = was.description, was.description_cut
				end
				keep_issue(issue.id, issue)
				table.insert(describe, issue.id)
				changed = true
			end
			if issue.updated and (not pass.newest or issue.updated > pass.newest) then
				pass.newest = issue.updated
			end
		end
		local info = if type(page.pageInfo) == "table" then page.pageInfo else {}
		local nodes = if type(page.nodes) == "table" then page.nodes else {}
		local oldest = nodes[#nodes] and nodes[#nodes].updatedAt
		local phases = first_phases(teams)
		local at = table.find(phases, pass.phase)
		if info.hasNextPage and oldest then
			if oldest ~= pass.before then
				pass.before, pass.after = oldest, nil
			else
				pass.after = info.endCursor
			end
		elseif at and phases[at + 1] then
			pass.phase, pass.before, pass.after = phases[at + 1], nil, nil
		else
			local newest = pass.newest
			if pass.since and (not newest or pass.since > newest) then
				newest = pass.since
			end
			-- A first pass leaves the newest change as it began: what changed while it read, in
			-- any phase, is past it.
			if type(pass.start) == "string" then
				newest = pass.start
			end
			for id in pass.stale or {} do
				if not written[id] then
					keep_issue(id, nil)
				end
			end
			nutria.storage.set("passes", if pass.since then (nutria.storage.get("passes") or 0) + 1 else 0)
			nutria.storage.set("cursor", newest)
			nutria.storage.delete("pass")
			pass = nil
			-- A write the cursor has passed is newer than no page still to come.
			local left = {}
			for id, at in (nutria.storage.get("written") or {}) do
				if type(newest) ~= "string" or at > newest then
					left[id] = at
				end
			end
			nutria.storage.set("written", left)
		end
		local wait = wait_after(answer, false)
		if wait then
			nutria.storage.set("wait", wait)
		end
		if not pass or wait then
			break
		end
	end
	if pass and pass.since and not stopped and not nutria.storage.get("wait") then
		-- More than a tick of unrelated changes: read the current open set
		-- next time instead of chasing a moving workspace backlog.
		nutria.storage.delete("cursor")
		nutria.storage.delete("pass")
	elseif pass then
		nutria.storage.set("pass", pass)
	end
	if changed then
		cap_issues(kept)
	end
	nutria.storage.set("describe", describe)
	return issues(), stopped
end

-- Reads the descriptions waiting (`describe`), of the issues still kept, in batches of
-- `DESCRIBED_AT_ONCE`, `DESCRIBE_REQUESTS` requests at most. A batch Linear can't give whole is
-- asked again one issue at a time; an issue it fails to give is moved to the back of what waits,
-- and after `DESCRIPTION_TRIES` its detail says it can't be read. So no batch is asked first
-- forever, and none holds the others back.
local function read_descriptions()
	local waiting = {}
	for _, id in (nutria.storage.get("describe") or {}) do
		if issues()[id] and not table.find(waiting, id) then
			table.insert(waiting, id)
		end
	end
	local tries = nutria.storage.get("describe_tries") or {}
	local requests = 0
	local first, back = {}, {}
	local stopped = false
	local at = 1
	local function settled(id)
		tries[id] = nil
	end
	local function failed(id)
		tries[id] = (tries[id] or 0) + 1
		if tries[id] >= DESCRIPTION_TRIES then
			describe(id, nil, false, true)
			settled(id)
		else
			table.insert(back, id)
		end
	end
	local function apply(nodes, ids)
		for _, node in nodes do
			if type(node) == "table" and node.id then
				describe(node.id, node.description, false, false)
			end
		end
		for _, id in ids do
			settled(id)
		end
	end
	while at <= #waiting and requests < DESCRIBE_REQUESTS and not stopped do
		local batch = slice(waiting, at, at + DESCRIBED_AT_ONCE - 1)
		at += #batch
		requests += 1
		local nodes, why, answer = ask_descriptions(batch)
		if nodes then
			apply(nodes, batch)
		elseif cant_ask(why, answer) then
			first = batch
			stopped = true
		else
			for n, id in batch do
				if stopped or requests >= DESCRIBE_REQUESTS then
					table.insert(first, id)
					continue
				end
				requests += 1
				local one, why_one, answer_one = ask_descriptions({ id })
				if one then
					apply(one, { id })
				elseif why_one == "large" then
					local start = description_start(answer_one.body)
					describe(id, start, true, start == nil)
					settled(id)
				elseif why_one == "too_large" then
					describe(id, nil, false, true)
					settled(id)
				elseif cant_ask(why_one, answer_one) then
					table.insert(first, id)
					stopped = true
				else
					failed(id)
				end
				if stopped then
					for _, rest in slice(batch, n + 1, #batch) do
						table.insert(first, rest)
					end
					break
				end
			end
		end
	end
	local left = first
	for _, id in slice(waiting, at, #waiting) do
		table.insert(left, id)
	end
	for _, id in back do
		table.insert(left, id)
	end
	nutria.storage.set("describe", left)
	nutria.storage.set("describe_tries", tries)
end

-- A sync: who the key is, once for each key set, then the teams the forms offer when they are
-- due, then what changed in the issues listed, published as the list. A refused key adds one
-- item that needs you and is not sent again: only a key set after it is. Rate limited, no
-- request goes until the window resets. The teams are due at sign-in, when the setting names
-- others, every `TEAMS_EVERY` ticks of the job, and on every `linear/sync` (`asked`).
local function sync(asked)
	local kept = account()
	local set_at = nutria.secrets.set_at("token")
	if not set_at then
		settle(kept)
		kept.refused = nil
		kept.key_at = nil
		kept.name = nil
		nutria.storage.set("account", kept)
		publish_list(NO_KEY)
		return
	end
	if kept.refused == set_at then
		publish_list(REFUSED)
		return
	end
	local signed_in = kept.key_at == set_at and kept.name ~= nil
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then
		if signed_in then
			publish_list(Words.signed_in(kept.name), wait, issues())
		else
			publish_list(UNREACHABLE, wait)
		end
		return
	end
	nutria.storage.delete("wait")
	if not signed_in then
		local data, why, answer = graphql("Viewer", VIEWER)
		if why == "refused" then
			return refused(kept, set_at)
		elseif why == "limited" then
			local until_ = wait_after(answer, true)
			nutria.storage.set("wait", until_)
			return publish_list(UNREACHABLE, until_)
		end
		local viewer = data and data.viewer
		if type(viewer) ~= "table" then
			return publish_list(UNREACHABLE)
		end
		settle(kept)
		-- Another account's key: what was read for the last one is not this one's.
		if kept.id ~= viewer.id then
			forget_issues()
			forget_teams()
		end
		asked = true
		kept.refused = nil
		kept.key_at = set_at
		kept.id = viewer.id
		kept.name = viewer.name or viewer.displayName
		nutria.storage.set("account", kept)
	end
	-- Other teams named: what is listed is read again from the start.
	local teams = named_teams()
	local sorted = table.clone(teams)
	table.sort(sorted)
	local named = table.concat(sorted, ",")
	if kept.teams ~= named then
		forget_issues()
		kept.teams = named
		nutria.storage.set("account", kept)
	end
	-- Teams named otherwise are read at once, unless that read failed: then, as every read,
	-- on the next `TEAMS_EVERY` ticks.
	local named_now = table.concat(slice(teams, 1, TEAMS_KEPT), ",")
	local due = asked
		or (
			nutria.storage.get("teams_for") ~= named_now
			and nutria.storage.get("teams_tried") ~= named_now
		)
		or (nutria.storage.get("teams_ticks") or 0) >= TEAMS_EVERY
	if due then
		local why = read_teams(kept, teams, PASS_TRIES)
		if why == "refused" then
			return refused(kept, set_at)
		elseif why == "limited" then
			return publish_list(Words.signed_in(kept.name), nutria.storage.get("wait"), issues())
		end
	end
	local issues, why = read_issues(kept, set_at, teams)
	if why == "refused" then
		return
	end
	if why ~= "limited" then
		read_descriptions()
	end
	local said = if why == "unreachable" then UNREACHABLE else Words.signed_in(kept.name)
	publish_list(said, nutria.storage.get("wait"), issues)
end

return {
	sync = sync,
}
