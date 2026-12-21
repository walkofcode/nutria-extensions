-- The teams the forms offer, with their states and members.

local Api = require("./api")
local Text = require("./text")

local TEAMS = Api.TEAMS
local YOUR_TEAMS = Api.YOUR_TEAMS
local graphql = Api.graphql
local nodes_of = Api.nodes_of
local wait_after = Api.wait_after
local slice = Text.slice

-- The teams kept, and what each keeps: past these, Linear's own pages hold the rest.
local TEAMS_KEPT = 20

local STATES_KEPT = 50

local MEMBERS_KEPT = 100

local TEAM_KEY = "team/"

-- Drops the teams kept, and what was said of them.
local function forget_teams()
	for _, key in nutria.storage.keys() do
		if string.sub(key, 1, #TEAM_KEY) == TEAM_KEY then
			nutria.storage.delete(key)
		end
	end
	nutria.storage.delete("teams")
	nutria.storage.delete("teams_for")
	nutria.storage.delete("teams_failures")
	nutria.storage.delete("teams_tried")
	nutria.storage.delete("missing_teams")
end

-- A team as kept: its states (`STATES_KEPT`), its default state and its first members
-- (`MEMBERS_KEPT`), and `viewer` among them whatever their place, so the forms always offer you.
local function kept_team(node, viewer)
	local states = {}
	for _, state in nodes_of(node.states) do
		if #states == STATES_KEPT then
			break
		end
		if type(state) == "table" then
			table.insert(states, {
				id = state.id,
				name = state.name,
				type = state.type,
				position = state.position,
			})
		end
	end
	local members = {}
	local you = false
	for _, member in nodes_of(node.members) do
		if #members == MEMBERS_KEPT then
			break
		end
		if type(member) == "table" then
			table.insert(members, { id = member.id, name = member.name })
			you = you or member.id == viewer.id
		end
	end
	if not you then
		table.insert(members, { id = viewer.id, name = viewer.name })
	end
	local default = type(node.defaultIssueState) == "table" and node.defaultIssueState.id or nil
	return {
		id = node.id,
		key = node.key,
		name = node.name,
		states = states,
		default = default,
		members = members,
	}
end

-- Reads the teams the forms offer (`Teams`): the first `TEAMS_KEPT` that `teams` names, in its
-- order, then yours by name, `TEAMS_KEPT` in all; each kept as `team/<id>`, and their ids in
-- order as `teams`. A named team Linear doesn't give this key is kept in `missing_teams`, for
-- the list to say. Gives why it couldn't, if it couldn't: what was kept stays, and the read
-- waits for the next `TEAMS_EVERY` ticks, as one that worked does.
local function read_teams(kept, teams, tries)
	teams = slice(teams, 1, TEAMS_KEPT)
	local data, why, answer
	if #teams > 0 then
		data, why, answer = graphql("Teams", TEAMS, { keys = teams })
	else
		data, why, answer = graphql("Teams", YOUR_TEAMS)
	end
	local yours = data and type(data.viewer) == "table" and data.viewer.teams
	if type(yours) ~= "table" then
		if why == "limited" then
			nutria.storage.set("wait", wait_after(answer, true))
		end
		nutria.storage.set("teams_ticks", 0)
		local failures = (nutria.storage.get("teams_failures") or 0) + 1
		local status = answer and answer.status or 0
		if #(nutria.storage.get("teams") or {}) == 0 and failures < (tries or 1)
			and (status < 400 or status >= 500 or why == "limited") then
			nutria.storage.set("teams_failures", failures)
			nutria.storage.delete("teams_tried")
			nutria.storage.delete("teams_for")
		else
			nutria.storage.delete("teams_failures")
			nutria.storage.set("teams_tried", table.concat(teams, ","))
		end
		return why or "unreachable"
	end
	local named = {}
	for _, node in nodes_of(data.teams) do
		if type(node) == "table" and type(node.key) == "string" then
			named[node.key] = node
		end
	end
	local order = {}
	local missing = {}
	for _, key in teams do
		if named[key] then
			table.insert(order, named[key])
		else
			table.insert(missing, key)
		end
	end
	local own = {}
	for _, node in nodes_of(yours) do
		if type(node) == "table" and type(node.key) == "string" and not table.find(teams, node.key) then
			table.insert(own, node)
		end
	end
	table.sort(own, function(a, b)
		return tostring(a.name) < tostring(b.name)
	end)
	for _, node in own do
		table.insert(order, node)
	end
	local ids = {}
	local wanted = {}
	for _, node in order do
		if #ids == TEAMS_KEPT then
			break
		end
		if type(node.id) == "string" and not wanted[node.id] then
			wanted[node.id] = true
			table.insert(ids, node.id)
			nutria.storage.set(TEAM_KEY .. node.id, kept_team(node, kept))
		end
	end
	for _, key in nutria.storage.keys() do
		if string.sub(key, 1, #TEAM_KEY) == TEAM_KEY and not wanted[string.sub(key, #TEAM_KEY + 1)] then
			nutria.storage.delete(key)
		end
	end
	nutria.storage.set("teams", ids)
	nutria.storage.set("teams_for", table.concat(teams, ","))
	nutria.storage.set("teams_ticks", 0)
	nutria.storage.delete("teams_failures")
	nutria.storage.delete("teams_tried")
	if #missing > 0 then
		nutria.storage.set("missing_teams", missing)
	else
		nutria.storage.delete("missing_teams")
	end
	local until_ = wait_after(answer, false)
	if until_ then
		nutria.storage.set("wait", until_)
		return "limited"
	end
	return nil
end

-- The team kept under `key`, with its states and members, if one is.
local function team_named(key)
	for _, id in (nutria.storage.get("teams") or {}) do
		local team = nutria.storage.get(TEAM_KEY .. id)
		if type(team) == "table" and team.key == key then
			return team
		end
	end
	return nil
end

-- The teams kept, in the order the forms offer them.
local function kept_teams()
	local teams = {}
	for _, id in (nutria.storage.get("teams") or {}) do
		local team = nutria.storage.get(TEAM_KEY .. id)
		if type(team) == "table" then
			table.insert(teams, team)
		end
	end
	return teams
end

return {
	TEAMS_KEPT = TEAMS_KEPT,
	forget_teams = forget_teams,
	read_teams = read_teams,
	team_named = team_named,
	kept_teams = kept_teams,
}
