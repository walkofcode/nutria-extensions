-- Writes to Linear, and one issue read again: what is kept and shown of what it answers.

local json = require("./json")
local Account = require("./account")
local Api = require("./api")
local Issues = require("./issues")
local List = require("./list")
local Text = require("./text")
local Words = require("./words")

local account = Account.account
local refused = Account.refused
local API = Api.API
local ISSUE_QUERY = Api.ISSUE_QUERY
local ask_descriptions = Api.ask_descriptions
local description_start = Api.description_start
local graphql = Api.graphql
local wait_after = Api.wait_after
local is_listed = Issues.is_listed
local issues = Issues.issues
local keep_issue = Issues.keep_issue
local named_teams = Issues.named_teams
local same = Issues.same
local summary = Issues.summary
local publish_list = List.publish_list
local first_chars = Text.first_chars
local first_kib = Text.first_kib
local KEY_REFUSED = Words.KEY_REFUSED
local MAYBE = Words.MAYBE
local NOT_MADE = Words.NOT_MADE
local NOT_SENT = Words.NOT_SENT
local NO_KEY = Words.NO_KEY
local UNREACHABLE = Words.UNREACHABLE
local asks_to_wait = Words.asks_to_wait

-- Sends Linear the write `operation` (`query` with `variables`), whose answer holds `field`:
-- what it answers (`what`: the issue unless named, or `false` for its success alone), or nil,
-- the one sentence the user reads, and whether Linear may have made it all the same (a lost
-- connection, a server error). Nothing is sent while sync waits on Linear's rate limit, or
-- once Linear refused the key set; a refused key and a rate limit are kept as sync keeps them.
local function write(operation, query, variables, field, what)
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then
		return nil, asks_to_wait(wait)
	end
	local kept = account()
	local set_at = nutria.secrets.set_at("token")
	if not set_at then
		return nil, NO_KEY
	elseif kept.refused == set_at then
		return nil, KEY_REFUSED
	end
	local sent, answer = pcall(nutria.http.request, {
		url = API,
		method = "POST",
		headers = { ["Content-Type"] = "application/json", Authorization = "{secret:token}" },
		body = json.encode({ operationName = operation, query = query, variables = variables }),
	})
	if not sent then
		-- Only a connection never made sent nothing; anything else may have reached Linear.
		local why = string.lower(tostring(answer))
		if string.find(why, "connection refused", 1, true) or string.find(why, "lookup", 1, true) then
			return nil, NOT_SENT
		end
		return nil, MAYBE, true
	end
	local read, body = pcall(json.decode, answer.body)
	if not read or type(body) ~= "table" then
		body = {}
	end
	local errors = if type(body.errors) == "table" then body.errors else {}
	for _, e in errors do
		local code = type(e) == "table" and type(e.extensions) == "table" and e.extensions.code
		if code == "AUTHENTICATION_ERROR" then
			refused(kept, set_at)
			return nil, KEY_REFUSED
		elseif code == "RATELIMITED" then
			local until_ = wait_after(answer, true)
			nutria.storage.set("wait", until_)
			return nil, asks_to_wait(until_)
		end
	end
	if answer.status == 401 then
		refused(kept, set_at)
		return nil, KEY_REFUSED
	elseif answer.status == 429 then
		local until_ = wait_after(answer, true)
		nutria.storage.set("wait", until_)
		return nil, asks_to_wait(until_)
	elseif answer.status >= 500 then
		-- A server error, or a gateway's timeout, can follow a write the origin made.
		return nil, MAYBE, true
	end
	local first = errors[1]
	if type(first) == "table" and type(first.message) == "string" then
		return nil, "Linear didn't take the change: " .. first_chars(first.message, 200)
	end
	local result = type(body.data) == "table" and body.data[field]
	if answer.status ~= 200 or type(result) ~= "table" then
		return nil, `Linear didn't take the change: it answered {answer.status}`
	end
	-- `what` names what the answer holds (the issue, by default); none: only its success.
	local made = if what == false then true else result[what or "issue"]
	if result.success ~= true or (what ~= false and type(made) ~= "table") then
		return nil, NOT_MADE
	end
	return made, nil
end

-- Keeps `issue` (a summary) as Linear answered it, if the list holds it, else drops it, and
-- publishes the list: shown at once, before the answer. The cursor stays, so the next sync
-- reads it again and keeps whichever is newer.
local function shown_now(issue)
	local kept = account()
	if is_listed(issue, kept, named_teams()) then
		keep_issue(issue.id, issue)
	else
		keep_issue(issue.id, nil)
	end
	-- What a write kept is newer than any page Linear read before it: sync keeps it over one.
	local written = {}
	for id, at in (nutria.storage.get("written") or {}) do
		written[id] = at
	end
	written[issue.id] = issue.updated
	nutria.storage.set("written", written)
	local wait = nutria.storage.get("wait")
	if wait and os.time() >= wait then
		wait = nil
	end
	-- Linear made the write: a list that can't be published doesn't make it an error.
	pcall(publish_list, Words.signed_in(kept.name), wait, issues())
end

-- What a write answered of an issue, with the description kept of it: what Linear has now.
local function written(node)
	local issue = summary(node)
	local old = issues()[issue.id]
	if old then
		issue.description, issue.description_cut = old.description, old.description_cut
		issue.description_unread = old.description_unread
	end
	shown_now(issue)
	return issue
end

-- Reads issue `id` from Linear, and the start of its description: the issue, kept again if the
-- list holds it, or nil and why not.
local function read_one(id)
	local wait = nutria.storage.get("wait")
	if wait and os.time() < wait then
		return nil, asks_to_wait(wait)
	end
	local data, why, answer = graphql("Issue", ISSUE_QUERY, { id = id })
	local node = data and data.issue
	if type(node) ~= "table" then
		if why == "refused" then
			refused(account(), nutria.secrets.set_at("token"))
			return nil, KEY_REFUSED
		elseif why == "limited" then
			local until_ = wait_after(answer, true)
			nutria.storage.set("wait", until_)
			return nil, asks_to_wait(until_)
		end
		return nil, UNREACHABLE
	end
	local issue = summary(node)
	local old = issues()[issue.id]
	local nodes, why_described, described = ask_descriptions({ issue.id })
	if nodes and type(nodes[1]) == "table" then
		issue.description, issue.description_cut = first_kib(nodes[1].description)
	elseif why_described == "large" then
		local start = description_start(described.body)
		issue.description = first_kib(start)
		issue.description_cut = start ~= nil
		issue.description_unread = start == nil or nil
	elseif why_described == "too_large" then
		issue.description_unread = true
	elseif old then
		issue.description, issue.description_cut = old.description, old.description_cut
		issue.description_unread = old.description_unread
	end
	if not same(old, issue) or (old and old.description ~= issue.description) then
		shown_now(issue)
	end
	return issue, nil
end

return {
	write = write,
	shown_now = shown_now,
	written = written,
	read_one = read_one,
}
