-- Words in the two languages Nutria speaks.

-- What a tree shows as `en` or `es`, by the language of whoever reads it. Only display text is
-- paired: ids, notices and a handler's arguments stay strings.
local function pair(en, es)
	return { en = en, es = es }
end

return {
	pair = pair,
}
