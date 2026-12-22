-- What the user is told about the key and about a request or a write that went wrong.

-- How to make a key that writes, as Linear's settings name it.
local MAKE_KEY = "create a personal API key with Read and Write access in Linear "
	.. "(Settings › Account › Security & access)"

local NO_KEY = `No Linear key: {MAKE_KEY}, then add it in Settings › Extensions › Linear`

local REFUSED =
	`Linear refused the key: {MAKE_KEY}, then set it in Settings › Extensions › Linear`

-- What a refused key's item says: whose it is, when the account has a name of its own.
local function refused_of(name)
	return if name == "Default"
		then REFUSED
		else `Linear refused the key of {name}: {MAKE_KEY}, then set it in Settings › Extensions › Linear`
end

local UNREACHABLE = "Linear can't be reached"

-- What a write that went wrong says.
local NOT_SENT = "Linear can't be reached: nothing was changed"

local MAYBE = "Linear didn't answer: the change may or may not have been made. "
	.. "Refresh shows what Linear has."

local CREATE_MAYBE = "Linear didn't answer: the issue may or may not have been created. "
	.. "Check before creating it again."

local NOT_MADE = "Linear didn't make the change"

local KEY_REFUSED = "Linear refused the key: set a new one in Settings › Extensions › Linear"

-- What a write says while Linear asks to wait, until `until_` (seconds since the epoch).
local function asks_to_wait(until_)
	return `Linear asks to wait: try again in {math.max(1, until_ - os.time())} s`
end

-- Only display text is paired. Tools, notices and handler arguments keep strings.
local function pair(en, es)
	return { en = en, es = es }
end

local function signed_in(name)
	return pair(`Signed in as {name}`, `Sesión iniciada como {name}`)
end

-- What a form's button says: Search for what only looks, Save for what changes Linear.
local search = pair("Search", "Buscar")
local save = pair("Save", "Guardar")

local priorities = {
	["No priority"] = "Sin prioridad", Urgent = "Urgente", High = "Alta", Medium = "Media", Low = "Baja",
}

local function priority(label)
	return if priorities[label] then pair(label, priorities[label]) else label
end

local KEY_HELP = "Crea una clave de API personal con permisos de lectura y escritura en Linear "
	.. "(Ajustes › Cuenta › Seguridad y acceso) y añádela en Ajustes › Extensiones › Linear."

return {
	pair = pair,
	search = search,
	save = save,
	priority = priority,
	signed_in = signed_in,
	missing_key = pair(NO_KEY, "Falta la clave de Linear. " .. KEY_HELP),
	refused_key = pair(REFUSED, "Linear rechazó la clave. " .. KEY_HELP),
	unreachable = pair(UNREACHABLE, "No se puede conectar con Linear"),
	NO_KEY = NO_KEY,
	REFUSED = REFUSED,
	refused_of = refused_of,
	UNREACHABLE = UNREACHABLE,
	NOT_SENT = NOT_SENT,
	MAYBE = MAYBE,
	CREATE_MAYBE = CREATE_MAYBE,
	NOT_MADE = NOT_MADE,
	KEY_REFUSED = KEY_REFUSED,
	asks_to_wait = asks_to_wait,
}
