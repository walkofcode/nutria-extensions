-- The comment a turn's end proposes, and writing and deleting it.

local Api = require("./api")
local Ids = require("./ids")
local Issues = require("./issues")
local Text = require("./text")
local Write = require("./write")

local COMMENT_CREATE = Api.COMMENT_CREATE
local COMMENT_DELETE = Api.COMMENT_DELETE
local COMMENT_QUERY = Api.COMMENT_QUERY
local graphql = Api.graphql
local new_id = Ids.new_id
local referenced = Issues.referenced
local first_bytes = Text.first_bytes
local trimmed = Text.trimmed
local write = Write.write

local handlers = {}

-- The most of a turn's answer a comment carries.
local COMMENT_BYTES = 2048

-- Who wrote a comment, as its last line says it: for the chat titled `title`.
local function signed(title)
	return `— written by Nutria for the chat “{title}”`
end

-- What the agent does between two parts of its answer: a part of the answer ends at each.
-- Anything else (a message queued, usage, limits) may come between two deltas of one part.
local AGENT_STEPS = {
	tool = true,
	reasoning = true,
	plan = true,
	permission_requested = true,
	question = true,
	answered = true,
	compaction = true,
}

-- What is kept of the last turn of `chat` read, under `read/<chat>`: `turn`, the seq of its
-- end, `from`, the seq its reading began after, and `id`, its comment's. A version before 0.2.0
-- kept a number: where its reading stopped.
local function last_read(chat)
	local kept = nutria.storage.get("read/" .. chat)
	return if type(kept) == "table" then kept else { turn = tonumber(kept) or 0 }
end

-- The last answer of the turn of `chat` that ended at `turn` (its last part of text, past the
-- agent's last step), or nil when it didn't complete; read from after `from`, the end of the
-- turn before. What follows the turn's end is another turn's, and is left for its own hook.
local function answer_of(chat, from, turn)
	local cursor = from
	local part, last = {}, nil
	-- The part being read is done: kept as the last answer unless it is empty.
	local function close()
		if trimmed(table.concat(part)) ~= "" then
			last = table.concat(part)
		end
		part = {}
	end
	for _ = 1, 20 do
		local read = nutria.chats.read(chat, cursor)
		for _, e in read.events do
			local event = e.event
			if event.kind == "turn_started" then
				part, last = {}, nil
			elseif event.kind == "text" then
				table.insert(part, event.delta)
			elseif event.kind == "turn_ended" then
				close()
				if e.seq >= turn then
					return if e.seq == turn and event.outcome == "completed" then last else nil
				end
			elseif AGENT_STEPS[event.kind] then
				close()
			end
		end
		if not read.more then
			break
		end
		cursor = read.last
	end
	return nil
end

-- `{ chat, turn }`: the turn of a chat that ended at `turn`. Linked to an issue, it proposes a
-- comment on it: the turn's answer, its first 2 KiB, and who wrote it. Nothing reaches Linear
-- from here: only Confirm, or the automatic write where the chat's project turns it on, writes
-- it. The comment's id is made now and kept before it is proposed, so Confirm, a Retry and Undo
-- all name the same one, and so does this turn heard again after a restart. A turn before the
-- last one read was proposed already.
function handlers.on_turn_end(input)
	local chat, turn = input.chat, input.turn
	local before = last_read(chat)
	if turn < before.turn then
		return nil
	end
	local reference, title = nil, nil
	for _, c in nutria.chats.list() do
		if c.id == chat then
			reference, title = c.external_ref, c.title
		end
	end
	local identifier, issue = referenced(reference)
	if not identifier then
		return nil
	end
	local again = turn == before.turn and before.id ~= nil
	local from = if again then before.from else before.turn
	local id = if again then before.id else new_id()
	local answer = trimmed(answer_of(chat, from, turn))
	nutria.storage.set("read/" .. chat, { turn = turn, from = from, id = id })
	if answer == "" then
		return nil
	end
	local label = signed(title or identifier)
	return {
		propose = {
			title = `Comment on {identifier}`,
			text = first_bytes(answer, COMMENT_BYTES) .. "\n\n" .. label,
			confirm = {
				handler = "comment",
				args = { issue = issue and issue.id or identifier, id = id, label = label },
			},
			undo = { handler = "uncomment", args = { id = id } },
		},
	}
end

-- What a Retry says when Linear can't be asked whether it has the comment already.
local CHECK_FAILED = "Couldn't check whether the comment was written, so nothing was sent"

-- `{ args = { issue, id, label }, text, automatic, chat }`: Confirm writes the comment, its
-- text as the card showed it or the user edited it, then who wrote it (`label`), unless the
-- text ends with it already; written with no click, its last line says so. A comment Linear
-- has already under its id (a lost answer, then Retry) is not written again, and none is
-- written while Linear can't be asked whether it has it.
function handlers.comment(call)
	local args = call.args or {}
	local body = tostring(call.text or "")
	local label = type(args.label) == "string" and args.label or ""
	if label ~= "" and string.sub(trimmed(body), -#label) ~= label then
		body = trimmed(body) .. "\n\n" .. label
	end
	if call.automatic then
		local last = "(— written by Nutria for the chat “[^\n]*”)$"
		body = string.gsub(body, last, "%1, without a click")
	end
	local data, why, answer = graphql("Comment", COMMENT_QUERY, { id = args.id })
	if data and type(data.comment) == "table" then
		return nil
	end
	-- Linear answered, and has no comment of that id: only then is it written.
	local absent = (data and data.comment == nil)
		or (why == "unreachable" and answer and answer.status < 500)
	if not absent then
		return { written = false, why = CHECK_FAILED }
	end
	local input = { id = args.id, issueId = args.issue, body = body }
	local made, failed, maybe =
		write("CommentCreate", COMMENT_CREATE, { input = input }, "commentCreate", "comment")
	if made then
		return nil
	elseif maybe then
		-- It may have reached Linear: the card says so until the user says which.
		error(failed, 0)
	end
	return { written = false, why = failed }
end

-- `{ args = { id } }`: Undo deletes the comment Confirm wrote, and only it.
function handlers.uncomment(call)
	local args = call.args or {}
	local done, why, maybe =
		write("CommentDelete", COMMENT_DELETE, { id = args.id }, "commentDelete", false)
	if done then
		return nil
	elseif maybe then
		error(why, 0)
	end
	return { undone = false, why = why }
end

return handlers
