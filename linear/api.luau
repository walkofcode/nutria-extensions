-- What Linear is asked over its API, and what its answers say of the key and of its limits.
-- The extension never reads the key: Nutria puts it into each request, bare in `Authorization`,
-- as Linear takes a personal key.

local json = require("./json")
local Text = require("./text")

local now_ms = Text.now_ms

local API = "https://api.linear.app/graphql"

local VIEWER = "query Viewer { viewer { id name displayName } }"

-- What a page, an issue read alone and a write's answer give of an issue.
local FIELDS = "id identifier title priority priorityLabel url updatedAt archivedAt "
	.. "state { id name type } assignee { id name } team { key }"

local NODES = "nodes { " .. FIELDS .. " } pageInfo { hasNextPage endCursor }"

-- One issue, read again: for Refresh, for Undo's check, and for an issue not kept.
local ISSUE_QUERY = "query Issue($id: String!) { issue(id: $id) { " .. FIELDS .. " } }"

-- A change to an issue: only the fields that changed.
local ISSUE_UPDATE = "mutation IssueUpdate($id: String!, $input: IssueUpdateInput!) { "
	.. "issueUpdate(id: $id, input: $input) { success issue { "
	.. FIELDS
	.. " } } }"

-- A new issue.
local ISSUE_CREATE = "mutation IssueCreate($input: IssueCreateInput!) { "
	.. "issueCreate(input: $input) { success issue { "
	.. FIELDS
	.. " } } }"

-- A turn-end comment, named by the id the proposal made for it, so a Retry after a lost answer
-- finds it rather than writing it twice; reading it, and deleting it (Undo).
local COMMENT_CREATE = "mutation CommentCreate($input: CommentCreateInput!) { "
	.. "commentCreate(input: $input) { success comment { id } } }"

local COMMENT_QUERY = "query Comment($id: String!) { comment(id: $id) { id } }"

local COMMENT_DELETE = "mutation CommentDelete($id: String!) { commentDelete(id: $id) { success } }"

-- The issues sync reads. A first pass reads your open issues (`viewer.assignedIssues`), then
-- the open issues of the teams named (`issues`); later passes read every change in the
-- workspace since the cursor, archived (and so deleted) issues too, and keep only those still
-- listed. What is listed is `first_phases`, `issue_filter` and `is_listed` alone.
local ASSIGNED = "query AssignedIssues($first: Int, $after: String, $filter: IssueFilter, "
	.. "$orderBy: PaginationOrderBy) { viewer { assignedIssues(first: $first, after: $after, "
	.. "filter: $filter, orderBy: $orderBy) { "
	.. NODES
	.. " } } }"

local ISSUES = "query Issues($first: Int, $after: String, $filter: IssueFilter, "
	.. "$orderBy: PaginationOrderBy, $includeArchived: Boolean) { issues(first: $first, "
	.. "after: $after, filter: $filter, orderBy: $orderBy, includeArchived: $includeArchived) { "
	.. NODES
	.. " } }"

-- The newest change in the workspace, read as a first pass begins: where its cursor is left, so
-- that whatever changes while the pass reads is read by the next one.
local NEWEST = "query NewestChange($first: Int, $orderBy: PaginationOrderBy, "
	.. "$includeArchived: Boolean) { issues(first: $first, orderBy: $orderBy, "
	.. "includeArchived: $includeArchived) { nodes { updatedAt } } }"

-- The teams the forms offer, each with its states and members: those the setting names, and
-- your first 20 as Linear lists them. With no team named, yours alone: a filter on no keys is
-- not asked of Linear. Every list is bounded, since Linear rejects a query whose complexity
-- (each list's nodes times its `first`, 50 when it gives none) is over 10,000 points: this one
-- costs about 7,700.
local TEAM = "nodes { id key name states(first: 50) { nodes { id name type position } } "
	.. "defaultIssueState { id } members(first: 100) { nodes { id name } } }"

local TEAMS = "query Teams($keys: [String!]) { teams(first: 20, filter: { key: { in: $keys } }) { "
	.. TEAM
	.. " } viewer { teams(first: 20) { "
	.. TEAM
	.. " } } }"

local YOUR_TEAMS = "query Teams { viewer { teams(first: 20) { " .. TEAM .. " } } }"

-- The descriptions of issues kept, by their ids: read apart from the pages, which list every
-- change in the workspace, so a large description elsewhere never makes a page too large to take.
local DESCRIPTIONS = "query IssueDescriptions($ids: [ID!]) { issues(first: 50, "
	.. "filter: { id: { in: $ids } }) { nodes { id description } } }"

-- An answer of descriptions past this is not decoded whole: a run must decode it within its
-- limit (100 ms), however many escapes it holds. A batch past it is asked again one issue at a
-- time, and one issue's past it gives the start of its description alone.
local DESCRIPTION_ANSWER_BYTES = 128 * 1024

-- What is decoded of a description too long to read whole: enough for its first KiB, however
-- many escapes it holds.
local DESCRIPTION_START_BYTES = 8 * 1024

-- Below this share of its requests left, sync waits for the window to reset.
local LOW = 0.1

-- How long a rate limit that names no reset is waited out, in seconds.
local WAIT = 60

-- A header of `answer`, as a number.
local function header(answer, name)
	return tonumber(answer and answer.headers and answer.headers[name])
end

-- Until when, in seconds since the epoch, Linear's answer asks sync to wait: rate limited, or
-- with under `LOW` of its requests left, until its window resets (in milliseconds, as Linear's
-- headers give it). None when it doesn't.
local function wait_after(answer, limited)
	local reset = header(answer, "x-ratelimit-requests-reset")
	if limited then
		if reset and reset > now_ms() then
			return math.ceil(reset / 1000)
		end
		return os.time() + (header(answer, "retry-after") or WAIT)
	end
	local left = header(answer, "x-ratelimit-requests-remaining")
	local limit = header(answer, "x-ratelimit-requests-limit")
	if left and limit and reset and left < limit * LOW and reset > now_ms() then
		return math.ceil(reset / 1000)
	end
	return nil
end

-- Asks Linear's API `operation` (`query` with `variables`). Gives the answer's data, or nil and
-- why not: "refused" when Linear refused the key, "limited" when it is rate limited,
-- "unreachable" for anything else; and the answer, for its headers.
local function graphql(operation, query, variables, max_bytes)
	local sent, answer = pcall(nutria.http.request, {
		url = API,
		method = "POST",
		headers = { ["Content-Type"] = "application/json", Authorization = "{secret:token}" },
		body = json.encode({ operationName = operation, query = query, variables = variables or {} }),
	})
	if not sent then
		-- Nutria takes no answer past 4 MiB, and says so.
		if string.find(tostring(answer), "is over 4 MiB", 1, true) then
			return nil, "too_large", nil
		end
		return nil, "unreachable", nil
	end
	if max_bytes and #answer.body > max_bytes then
		return nil, "large", answer
	end
	local read, body = pcall(json.decode, answer.body)
	if not read or type(body) ~= "table" then
		body = {}
	end
	-- Linear's docs give a refused key no status: its error's code says it.
	for _, e in (type(body.errors) == "table" and body.errors or {}) do
		local code = type(e) == "table" and type(e.extensions) == "table" and e.extensions.code
		if code == "AUTHENTICATION_ERROR" then
			return nil, "refused", answer
		elseif code == "RATELIMITED" then
			return nil, "limited", answer
		end
	end
	if answer.status == 401 then
		return nil, "refused", answer
	elseif answer.status == 429 then
		return nil, "limited", answer
	end
	if answer.status ~= 200 or type(body.data) ~= "table" then
		return nil, "unreachable", answer
	end
	return body.data, nil, answer
end

-- The nodes of a connection Linear answers, none when it gives none.
local function nodes_of(connection)
	local nodes = type(connection) == "table" and connection.nodes
	return if type(nodes) == "table" then nodes else {}
end

-- The start of the description an answer for one issue holds, read from its text as written:
-- an answer too long to decode whole within a run.
local function description_start(body)
	local _, open = string.find(body, '"description":"', 1, true)
	if not open then
		return nil
	end
	local raw = string.sub(body, open + 1, open + DESCRIPTION_START_BYTES)
	local read, text = pcall(json.decode_string_start, raw)
	return if read then text else nil
end

-- Asks Linear for the descriptions of `ids`: the nodes, or why not and the answer.
local function ask_descriptions(ids)
	local data, why, answer =
		graphql("IssueDescriptions", DESCRIPTIONS, { ids = ids }, DESCRIPTION_ANSWER_BYTES)
	local nodes = data and type(data.issues) == "table" and data.issues.nodes
	if data and type(nodes) ~= "table" then
		return nil, "unreachable", answer
	end
	return nodes, why, answer
end

-- Whether Linear can't be asked now, rather than failing this request: no connection, rate
-- limited, or the key refused. What waits is asked again on a later sync, with no try counted.
local function cant_ask(why, answer)
	return why == "limited" or why == "refused" or (why == "unreachable" and answer == nil)
end

return {
	API = API,
	VIEWER = VIEWER,
	ISSUE_QUERY = ISSUE_QUERY,
	ISSUE_UPDATE = ISSUE_UPDATE,
	ISSUE_CREATE = ISSUE_CREATE,
	COMMENT_CREATE = COMMENT_CREATE,
	COMMENT_QUERY = COMMENT_QUERY,
	COMMENT_DELETE = COMMENT_DELETE,
	ASSIGNED = ASSIGNED,
	ISSUES = ISSUES,
	NEWEST = NEWEST,
	TEAMS = TEAMS,
	YOUR_TEAMS = YOUR_TEAMS,
	wait_after = wait_after,
	graphql = graphql,
	nodes_of = nodes_of,
	description_start = description_start,
	ask_descriptions = ask_descriptions,
	cant_ask = cant_ask,
}
