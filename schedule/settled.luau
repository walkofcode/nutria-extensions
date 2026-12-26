-- How a run ended, as Nutria tells it (`chat.settled`), and what follows. Nutria tells it again
-- until this ends without an error, so each step can be done twice: the end is written first,
-- then its summary, and the session is closed last.

local L = require("./look")
local Runs = require("./runs")
local T = require("./tasks")

local D = {}

local ENDED = { finished = true, failed = true, closed = true, skipped = true }

-- Whether what a run was gives way to `how`. Closing a session that finished or failed changes
-- nothing of how it went. One that failed may be gone on with, and finish.
local function gives_way(was, how)
	if how == "closed" then
		return not ENDED[was] or was == "skipped"
	end
	return was ~= "finished"
end

function D.settled(told, clock)
	local once, how = told.once, told.how
	local id = string.match(once or "", "^(t%d+):")
	if not id then
		return
	end
	if not T.get(id) then
		-- The task was removed with its session going: nobody waits for it.
		if how == "finished" then
			nutria.chats.close({ chat = told.chat })
		end
		return
	end
	local under_way = T.live(id).run
	local ours = under_way ~= nil and under_way.once == once
	if ours and under_way.long and how ~= "failed" then
		-- It was said that it goes on: that is over. A failure says its own in its place.
		T.settle_item(id)
	end
	Runs.put(id, once, function(row)
		if not row and not ours then
			return nil
		end
		row = row or { at = under_way.at, project = under_way.project }
		if row.how and not gives_way(row.how, how) then
			return nil
		end
		row.how, row.why, row.chat = how, nil, told.chat
		row.ended = if how == "needs_you" then nil else row.ended or clock.now
		return row
	end)
	if how == "needs_you" then
		T.keep(id, function(live)
			if live.run and live.run.once ~= once then
				return nil
			end
			-- One that had failed and was gone on with is under way again.
			live.run = live.run or { once = once, at = clock.now }
			live.run.how, live.run.why, live.run.chat = how, nil, told.chat
			return live
		end)
	elseif how == "failed" then
		L.failed(id, once)
	else
		T.keep(id, function(live)
			if live.run and live.run.once == once then
				live.run = nil
			end
			if how == "finished" then
				live.fails = nil
			end
			return live
		end)
	end
	if how == "finished" then
		T.settle_item(id)
	end
	T.mark(id)
	if how ~= "needs_you" then
		Runs.say(id, once, told.said)
	end
	if how == "finished" then
		-- Refused when the user wrote in it: then it is theirs, and it stays open.
		nutria.chats.close({ chat = told.chat })
	end
end

-- A session was removed, or its history cleared: what it said goes, and the way to it.
function D.forget(chat)
	for _, id in T.ids() do
		for _, row in Runs.rows(id) do
			if row.chat == chat then
				Runs.unsay(id, row.once)
				Runs.put(id, row.once, function(now)
					if now then
						now.chat, now.cut, now.gone = nil, nil, true
						if not ENDED[now.how] then
							now.how = "closed"
						end
					end
					return now
				end)
				local long
				T.keep(id, function(live)
					if not live.run or live.run.once ~= row.once then
						return nil
					end
					long = live.run.long
					live.run = nil
					return live
				end)
				if long then
					T.settle_item(id)
				end
				T.mark(id)
			end
		end
	end
end

return D
