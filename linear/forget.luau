-- What Linear forgets of a chat. Linear 0.3.0 and earlier kept, under `read/<chat>`, the last
-- turn of a linked chat they read and the id of the comment they proposed for it (before 0.2.0,
-- only a number: where the reading stopped). Nothing reads those since 0.3.1, so every start
-- sweeps them: a chat's id stays in no storage of Linear's.

local READ = "read/"

local forget = {}

function forget.on_start()
	for _, key in nutria.storage.keys() do
		if string.sub(key, 1, #READ) == READ then
			nutria.storage.delete(key)
		end
	end
end

-- Nutria says `chat` was removed for good or its history cleared.
function forget.on_chat_removed(args)
	nutria.storage.delete(READ .. args.chat)
end

return forget
