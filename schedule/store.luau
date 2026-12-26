-- What is kept, and how it is changed. Handlers cross at every call to Nutria, so a value is
-- written only if it is still what was read (`storage.replace`), and tried again when it isn't.
--
--   task:<id>         what a task is, without its text
--   text:<id>:<n>     the text of one version; it never changes, a new version has another
--   live:<id>         what is under way: the last occasion attended, the next, the run going
--   runs:<id>         its last 50 runs, newest first, without their summaries
--   said:<id>         the summaries, by run
--   draft:<n>         a form not saved yet
--   sizes             the bytes each task's text and history take
--   marks             the tasks that wait for the user
--   limit             until when the day's sessions are used up
--   made              how many ids of each kind were given

local S = {}

function S.copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for key, inner in value do
		out[key] = S.copy(inner)
	end
	return out
end

-- Puts at `key` what `change` makes of what is there, given as a copy. `change` returns nothing
-- to leave it as it is. Gives what is kept now (nothing when left) and `change`'s second value.
-- `change` may run more than once.
function S.update(key, change)
	for _ = 1, 50 do
		local was = nutria.storage.get(key)
		local value, more = change(S.copy(was))
		if value == nil then
			return nil, more
		end
		if nutria.storage.replace(key, was, value) then
			return value, more
		end
	end
	error("The scheduled tasks are busy. Try again.", 0)
end

-- A number of `kind` no other call was given. Tasks count apart: theirs is typed by people.
function S.number(kind)
	local made = S.update("made", function(made)
		made = made or {}
		made[kind] = (made[kind] or 0) + 1
		return made
	end)
	return made[kind]
end

-- The bytes `text` takes as it is stored: quotes, backslashes and control characters are
-- written longer than they are.
function S.size(text)
	local _, short = string.gsub(text, '["\\\b\f\n\r\t]', "")
	local _, control = string.gsub(text, "[\0-\7\11\14-\31]", "")
	return #text + 2 + short + control * 5
end

-- The ids of what is kept under `kind`, in order.
function S.ids(kind)
	local out = {}
	local start = kind .. ":"
	for _, key in nutria.storage.keys() do
		if string.sub(key, 1, #start) == start then
			table.insert(out, string.sub(key, #start + 1))
		end
	end
	return out
end

return S
