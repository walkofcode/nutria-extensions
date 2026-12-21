-- What Nutria asks of an account: whether its key works, as whom and in which workspace, and the
-- teams its settings choose from.

local Api = require("./api")
local Text = require("./text")

local graphql = Api.graphql
local nodes_of = Api.nodes_of
local first_chars = Text.first_chars

-- Linear's largest page, and the pages read: Nutria takes 500 choices at most.
local PAGE = 250

local PAGES = 2

-- A name in the one line that says who an account is.
local NAME_CHARS = 60

local CONNECTED = `query Connected \{ viewer \{ name displayName } organization \{ name } `
	.. `teams(first: {PAGE}) \{ nodes \{ id } pageInfo \{ hasNextPage } } }`

local TEAM_CHOICES = `query TeamChoices($after: String) \{ teams(first: {PAGE}, after: $after) \{ `
	.. `nodes \{ key name } pageInfo \{ hasNextPage endCursor } } }`

local REFUSED = {
	en = "Linear doesn't accept this key. Create another in Linear and paste it whole.",
	es = "Linear no acepta esta clave. Crea otra en Linear y pégala entera.",
}

-- Why Linear could not be asked, raised for Nutria to say.
local function cant_ask(why)
	error(if why == "limited" then "Linear asks to wait. Try again in a minute." else "Linear can't be reached.", 0)
end

local function name_of(of)
	local name = type(of) == "table" and (of.name or of.displayName)
	return if type(name) == "string" and name ~= "" then first_chars(name, NAME_CHARS) else nil
end

local handlers = {}

function handlers.check_account()
	local data, why = graphql("Connected", CONNECTED)
	if why == "refused" then
		return { refused = REFUSED }
	end
	local who = data and name_of(data.viewer)
	if not who then
		cant_ask(why)
	end
	local where = name_of(data.organization) or "Linear"
	local teams = #nodes_of(data.teams)
	local more = if type(data.teams) == "table" and type(data.teams.pageInfo) == "table"
		and data.teams.pageInfo.hasNextPage then "+" else ""
	local plural = if teams == 1 and more == "" then "" else "s"
	return {
		connected = {
			en = `Connected to {where} as {who}, {teams}{more} team{plural}`,
			es = `Conectado a {where} como {who}, {teams}{more} equipo{plural}`,
		},
	}
end

-- Every team the key sees, by its key, which is what the setting `teams` names.
function handlers.team_choices()
	local choices, after = {}, nil
	for _ = 1, PAGES do
		local data, why = graphql("TeamChoices", TEAM_CHOICES, { after = after })
		if not data then
			cant_ask(why)
		end
		for _, team in nodes_of(data.teams) do
			if type(team) == "table" and type(team.key) == "string" and team.key ~= "" then
				local name = name_of(team)
				table.insert(choices, {
					value = team.key,
					label = if name then `{name} ({team.key})` else team.key,
				})
			end
		end
		local info = type(data.teams) == "table" and data.teams.pageInfo
		after = if type(info) == "table" and info.hasNextPage then info.endCursor else nil
		if not after then
			break
		end
	end
	table.sort(choices, function(a, b)
		return a.label < b.label
	end)
	return choices
end

return handlers
