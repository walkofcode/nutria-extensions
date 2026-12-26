-- What the section and the tools say, in both languages.

local pair = require("./lib/words").pair

local W = {}

-- One text of several, each in both languages or the same in both.
function W.join(...)
	local en, es = {}, {}
	for _, part in { ... } do
		table.insert(en, if type(part) == "table" then part.en else part)
		table.insert(es, if type(part) == "table" then part.es else part)
	end
	return pair(table.concat(en), table.concat(es))
end

-- `list` with `between` in the middle of each two.
function W.listed(list, between)
	local parts = {}
	for i, one in list do
		if i > 1 then
			table.insert(parts, between)
		end
		table.insert(parts, one)
	end
	return W.join(table.unpack(parts))
end

W.days = {
	mon = pair("Mon", "lun"),
	tue = pair("Tue", "mar"),
	wed = pair("Wed", "mié"),
	thu = pair("Thu", "jue"),
	fri = pair("Fri", "vie"),
	sat = pair("Sat", "sáb"),
	sun = pair("Sun", "dom"),
}

W.whole_days = {
	mon = pair("Monday", "Lunes"),
	tue = pair("Tuesday", "Martes"),
	wed = pair("Wednesday", "Miércoles"),
	thu = pair("Thursday", "Jueves"),
	fri = pair("Friday", "Viernes"),
	sat = pair("Saturday", "Sábado"),
	sun = pair("Sunday", "Domingo"),
}

local MONTHS = {
	pair("Jan", "ene"),
	pair("Feb", "feb"),
	pair("Mar", "mar"),
	pair("Apr", "abr"),
	pair("May", "may"),
	pair("Jun", "jun"),
	pair("Jul", "jul"),
	pair("Aug", "ago"),
	pair("Sep", "sep"),
	pair("Oct", "oct"),
	pair("Nov", "nov"),
	pair("Dec", "dic"),
}

local ORDER = { "mon", "tue", "wed", "thu", "fri", "sat", "sun" }

local function days_since(year, month, day)
	return os.time({ year = year, month = month, day = day, hour = 12 }) // 86400
end

-- A day, named by how near it is to today when it is near.
local function day_words(clock, year, month, day)
	local today = clock.at(clock.now)
	local number = days_since(year, month, day)
	local ahead = number - days_since(today.year, today.month, today.day)
	if ahead == 0 then
		return pair("Today", "Hoy")
	elseif ahead == 1 then
		return pair("Tomorrow", "Mañana")
	elseif ahead == -1 then
		return pair("Yesterday", "Ayer")
	end
	local name = W.days[ORDER[(number + 3) % 7 + 1]]
	local words = W.join(name, ` {day} `, MONTHS[month])
	return if year == today.year then words else W.join(words, ` {year}`)
end

-- A moment, in this machine's hour.
function W.moment(clock, seconds)
	local p = clock.at(seconds)
	return W.join(day_words(clock, p.year, p.month, p.day), string.format(", %02d:%02d", p.hour, p.minute))
end

-- A moment as a tool answers it.
function W.stamp(clock, seconds)
	if not seconds then
		return nil
	end
	local p = clock.at(seconds)
	return string.format("%04d-%02d-%02d %02d:%02d", p.year, p.month, p.day, p.hour, p.minute)
end

function W.when(clock, when)
	if when.kind == "days" then
		local days = when.days
		local text = pair("Every day", "Todos los días")
		if days and table.concat(days, " ") == "mon tue wed thu fri" then
			text = pair("Monday to Friday", "De lunes a viernes")
		elseif days and #days == 1 then
			text = W.whole_days[days[1]]
		elseif days then
			local names = {}
			for _, day in days do
				table.insert(names, W.days[day])
			end
			text = W.listed(names, ", ")
		end
		return W.join(text, " · ", table.concat(when.at, ", "))
	elseif when.kind == "every" then
		return W.join(if when.hours == 1 then pair("Every hour", "Cada hora")
			else pair(`Every {when.hours} hours`, `Cada {when.hours} horas`),
			pair(" from ", " desde las "), when.first)
	elseif when.kind == "month" then
		return W.join(pair(`Day {when.day} of each month`, `El día {when.day} de cada mes`), " · ", when.at,
			if when.day > 28 then pair(" (the last day of a shorter month)", " (el último día si el mes es más corto)") else "")
	end
	local y, m, d = string.match(when.date, "^(%d+)-(%d+)-(%d+)$")
	return W.join(pair("Once · ", "Una vez · "), day_words(clock, tonumber(y), tonumber(m), tonumber(d)), ", ", when.at)
end

-- How a run went, or why it did not.
W.how = {
	starting = pair("Starting", "Empezando"),
	waiting = pair("Waiting to start", "Esperando para empezar"),
	going = pair("Running", "En marcha"),
	needs_you = pair("Needs your answer", "Espera tu respuesta"),
	finished = pair("Finished", "Terminada"),
	failed = pair("Failed", "Falló"),
	closed = pair("Closed before it finished", "Se cerró antes de terminar"),
	skipped = pair("Skipped", "Omitida"),
}

W.why = {
	previous = pair("the previous one had not ended", "la anterior no había terminado"),
	open_limit = pair("the most sessions at a time are already going or waiting for your answer",
		"ya hay el máximo de sesiones en marcha o esperando tu respuesta"),
	day_limit = pair("the most sessions in 24 hours were already started", "ya empezó el máximo de sesiones en 24 horas"),
	held = pair("a backup was restored: press Continue in Needs you", "se restauró una copia: pulsa Continuar en Te necesita"),
	restore = pair("it was due before the restored backup was continued", "tocaba antes de continuar tras restaurar la copia"),
	late = pair("it was more than an hour late", "llegaba más de una hora tarde"),
	changed = pair("the task was changed or paused first", "la tarea cambió o se pausó antes"),
	project = pair("Schedule is off in its project", "Schedule está desactivada en su proyecto"),
	mode = pair("its mode is not allowed for scheduled sessions", "su modo no se permite en sesiones programadas"),
	agent = pair("its agent or model is not on this machine", "su agente o modelo no está en esta máquina"),
	error = pair("Nutria could not start it", "Nutria no pudo empezarla"),
}

-- A run in one line.
function W.run(row)
	local text = W.how[row.how] or W.how.failed
	local why = row.why and W.why[row.why]
	return if why then W.join(text, ": ", why) else text
end

function W.late(row)
	if not row.late then
		return nil
	end
	local minutes = row.late // 60
	if minutes < 60 then
		return pair(`{minutes} min late`, `{minutes} min tarde`)
	elseif minutes < 2880 then
		return pair(`{minutes // 60} h late`, `{minutes // 60} h tarde`)
	end
	return pair(`{minutes // 1440} days late`, `{minutes // 1440} días tarde`)
end

W.state = {
	on = pair("On", "Activa"),
	waiting = pair("Waits for you to turn it on", "Espera a que la actives"),
	paused = pair("Paused", "En pausa"),
	failed = pair("Off: it failed three times in a row", "Desactivada: falló tres veces seguidas"),
	done = pair("Done", "Hecha"),
}

return W
