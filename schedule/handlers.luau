-- Schedule: starts a session at its time with what the user wrote, and shows how it went.

local Clock = require("./clock")
local Door = require("./door")
local L = require("./look")
local Settled = require("./settled")
local T = require("./tasks")

local handlers = {}

-- Whatever changes a task may change whether one waits for the user, which is all the
-- published section says.
local function then_door(handler)
	return function(input)
		local answer = handler(input)
		Door.publish()
		return answer
	end
end

for _, part in { require("./panel"), require("./tools") } do
	for name, handler in part do
		handlers[name] = if name == "render" or name == "more" then handler else then_door(handler)
	end
end

handlers.on_start = then_door(function()
	T.tidy(os.time())
end)

handlers.look = then_door(function()
	L.look(Clock.read())
end)

handlers.settled = then_door(function(told)
	Settled.settled(told, Clock.read())
end)

handlers.forget = then_door(function(told)
	Settled.forget(told.chat)
end)

return handlers
