local H = require("./history")
local Q = require("./queue")
local M = require("./manage")
local pair = require("./lib/words").pair
local Text = require("./lib/text")
local panel = {}

local function action(key, title, command)
	return { t = "action", key = key, title = title, action = command }
end

local function call(handler,args)
	return { ["do"] = "ext.call", handler = handler, args = args }
end

local function remove(what, title, question, id)
	return action(what, title, { ["do"] = "confirm", prompt = question,
		action = call("remove", { id = id, what = what, confirm = true }) })
end

local function stamp(row)
	local seconds = row.seconds or 0
	return os.date("!%Y-%m-%d %H:%M UTC",row.created) .. string.format(" · %d:%02d",seconds//60, seconds%60)
end

local function detail(children, row, project)
	table.insert(children, action("back", pair("Back to history","Volver al historial"), call("browse")))
	table.insert(children, { t = "item", key = "when", title = project .. " · " .. stamp(row), note = Q.words[row.state] })
	if row.chat_title then
		table.insert(children, { t = "item", key = "chat", title = row.chat_title })
	end
	if row.file then
		table.insert(children, { t = "audio", key = "audio", file = row.file, seconds = row.seconds or 0,
			label = pair("Recording","Grabación"), fallback = { t = "item",
				title = pair("Update Nutria to hear it","Actualiza Nutria para escucharlo") } })
		local days = H.days(project)
		local untilDate = os.date("!%Y-%m-%d",row.created + days * 86400)
		local kept = if days == 0 or (row.state ~= "ready" and row.state ~= "empty")
			then pair("Audio kept","Audio guardado")
			else pair("Audio kept until " .. untilDate,"Audio guardado hasta el " .. untilDate)
		table.insert(children, { t = "item", key = "kept", title = kept })
	end
	if row.state == "missing" then
		table.insert(children, action("hex", "Hex", { ["do"] = "open_url", url = "https://github.com/anomalyco/hex" }))
	end
	if row.text and row.text ~= "" then
		local remaining = row.text
		while #remaining > 0 do
			local part = Text.first_bytes(remaining, 7500)
			table.insert(children,{t="item",key="text" .. #remaining,title=part})
			remaining = string.sub(remaining,#part+1)
		end
		table.insert(children, action("insert", pair("Put in the message box","Poner en el cuadro de mensaje"),
			{ ["do"] = "composer.insert", text = row.text }))
		table.insert(children, action("copy", pair("Copy","Copiar"), { ["do"] = "copy", text = row.text }))
	end
	if row.file then
		table.insert(children, action("retry", pair("Transcribe again","Volver a transcribir"), call("again",{id=row.id})))
		table.insert(children, remove("audio",pair("Delete audio","Borrar audio"),
			pair("Delete this audio and keep the text?","¿Borrar este audio y guardar el texto?"),row.id))
	end
	table.insert(children, remove("recording",pair("Delete audio and text","Borrar audio y texto"),
		pair("Delete this recording and its text?","¿Borrar esta grabación y su texto?"),row.id))
end

local function list(children,dest,w)
	table.insert(children, { t="form",key="search",title=pair("Search","Buscar"),children={
		{t="field",key="text",name="text",title=pair("Words","Palabras"),input={kind="text",value=w.text or ""}},
	}, submit=call("browse"),submit_title=pair("Search","Buscar") })
	if H.warning() then
		table.insert(children,{t="item",key="warning",title=pair("History storage is over 80% full","El historial ocupa más del 80 %")})
		table.insert(children,remove("oldest",pair("Delete oldest month","Borrar el mes más antiguo"),
			pair("Delete the oldest month of audio and text in this project?","¿Borrar el mes más antiguo de audio y texto de este proyecto?")))
	end
	local rows, after = H.page(dest,w.text,w.after)
	for _, row in rows do
		local state = Q.words[row.state]
		local label = stamp(row) .. " · " .. (row.text or "")
		table.insert(children,action("row" .. row.id,pair(label .. " · " .. state.en,label .. " · " .. state.es),
			call("browse",{id=row.id})))
	end
	if after then
		table.insert(children,action("more",pair("Search older","Buscar anteriores"),call("browse",{after=after})))
	elseif #rows == 0 then
		table.insert(children,{t="item",key="none",title=pair("No recordings found","No se encontraron grabaciones")})
	end
	table.insert(children,action("refresh",pair("Refresh","Actualizar"),call("browse")))
	table.insert(children,action("options",pair("Project options","Opciones del proyecto"),call("browse",{options=true})))
end

local function options(children)
	table.insert(children,action("back",pair("Back to history","Volver al historial"),call("browse")))
	table.insert(children,remove("project",pair("Delete project history","Borrar historial del proyecto"),
		pair("Delete all audio and text in this project?","¿Borrar todo el audio y texto de este proyecto?")))
end

-- Only a window that opened the door receives private data. No history
-- lookup, even on error, is part of a shared render.
function panel.render(input)
	local w = input.window
	local children = {}
	if not w or not w.open then
		table.insert(children,action("open",pair("Open the history","Abrir el historial"),call("browse")))
	else
		local project = input.scope.project
		local dest = H.destination(project)
		local row = w.id and H.find(dest,w.id)
		if w.options then options(children)
		elseif row then detail(children,row,project)
		else list(children,dest,w) end
	end
	return {t="list",title="Voice",children=children}
end

function panel.browse(input)
	local a = input.args or {}
	local w = {open=true,options=a.options,id=a.id,after=a.after,text=input.window and input.window.text}
	if input.values and input.values.text then w.text = Text.first_bytes(input.values.text,500) end
	return {window=w,tree=panel.render({scope=input.scope,window=w})}
end

function panel.again(input)
	Q.retry(H.find(H.destination(input.scope.project),input.args.id))
	return panel.browse(input)
end

function panel.remove(input)
	M.remove(H.destination(input.scope.project),input.args)
	input.args = {}
	return panel.browse(input)
end

return panel
