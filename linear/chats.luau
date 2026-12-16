-- Chats linked to an issue: their card and panel, and the ticks of New chat and Close chat.

local Api = require("./api")
local Issues = require("./issues")
local Teams = require("./teams")
local Views = require("./views")
local Words = require("./words")
local Write = require("./write")

local ISSUE_UPDATE = Api.ISSUE_UPDATE
local referenced = Issues.referenced
local team_named = Teams.team_named
local issue_card = Views.issue_card
local issue_member = Views.issue_member
local NOT_SENT = Words.NOT_SENT
local UNREACHABLE = Words.UNREACHABLE
local read_one = Write.read_one
local write = Write.write
local written = Write.written

local handlers = {}

-- An offer's move of the issue `reference` names to its team's first state of type `kind`
-- (by position), unless Linear has it already of one of the types `already`: what it says,
-- as the window's notice. Nothing is written when the issue can't be read.
local function moved_to_first(reference, kind, already)
	local identifier = referenced(reference)
	if not identifier then
		return { notice = "This chat names no Linear issue: nothing was changed" }
	end
	-- What Linear has now, not what the last sync kept: a move since then is left as it is.
	local issue, why = read_one(identifier)
	if not issue then
		return { notice = if why == UNREACHABLE then NOT_SENT else why }
	end
	if table.find(already, issue.type) then
		return { notice = `{issue.identifier} is already {issue.state}: nothing was changed` }
	end
	local team = team_named(issue.team)
	if not team then
		return { notice = `Nutria keeps no states for {issue.team}: nothing was changed` }
	end
	local first = nil
	for _, state in (team.states or {}) do
		if state.type == kind and (not first or (state.position or 0) < (first.position or 0)) then
			first = state
		end
	end
	if not first then
		return { notice = `{issue.team} has no {kind} state: nothing was changed` }
	end
	local update = { id = issue.id, input = { stateId = first.id } }
	local node, why = write("IssueUpdate", ISSUE_UPDATE, update, "issueUpdate")
	if not node then
		return { notice = why }
	end
	local now = written(node)
	return { notice = `Moved {now.identifier} to {now.state}` }
end

-- `{ reference, chat }`, ticked in New chat once the chat is made: the issue to its team's
-- first started state.
function handlers.start_work(input)
	return moved_to_first(input.reference, "started", { "started", "completed", "canceled" })
end

-- `{ reference, chat }`, ticked in Close chat once the chat is closed: the issue to its
-- team's first completed state.
function handlers.mark_done(input)
	return moved_to_first(input.reference, "completed", { "completed", "canceled" })
end

-- What chat `chat` is linked to, as this machine lists it.
local function reference_of(chat)
	for _, c in (nutria.chats.list() or {}) do
		if type(c) == "table" and c.id == chat then
			return c.external_ref
		end
	end
	return nil
end

-- Publishes the panel member of chat `chat`, when it is linked to an issue: its identifier.
local function publish_member(chat)
	local identifier, issue = referenced(reference_of(chat))
	if identifier then
		nutria.ui.publish("linear/issue", { chat = chat }, issue_member(identifier, issue))
	end
	return identifier, issue
end

-- `{ scope }`: the panel member of a chat with none yet. One not linked to an issue gets
-- nothing of its own: its panel shows the list, as this machine publishes it machine-wide.
function handlers.render_issue(input)
	local scope = type(input) == "table" and input.scope
	local chat = type(scope) == "table" and scope.chat
	if type(chat) == "string" then
		publish_member(chat)
	end
end

-- `{ chat }`: a chat made linked to an issue gets its card and its panel member, from what is
-- kept (a hook reaches no host).
function handlers.on_chat_created(input)
	local chat = type(input) == "table" and input.chat
	if type(chat) ~= "string" then
		return
	end
	local identifier, issue = publish_member(chat)
	if identifier then
		nutria.chats.card(chat, "linear/card", issue_card(identifier, issue))
	end
end

return handlers
