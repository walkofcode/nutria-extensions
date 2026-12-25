local Words = require("./words")
local pair = Words.pair
local Links = require("./links")
local Fields = require("./fields")
-- Read only the detail in front of the reader. A workspace sync never downloads comments.
local Api = require("./api")
local Account = require("./account")
local Write = require("./write")
local Text = require("./text")
local Ids = require("./lib/ids")

local QUERY = [[query Issue($id: String!, $before: String) {
 issue(id: $id) {
   team { id } parent { id identifier title }
   children(first: 30) { nodes { id identifier title } }
   relations(first: 30) { nodes { type relatedIssue { id identifier title } } }
   inverseRelations(first: 30) { nodes { type issue { id identifier title } } }
   id estimate dueDate project { id name } projectMilestone { id name }
   cycle { id name number } labels(first: 50) { nodes { id name } }
   comments(first: 20, after: $before) {
    nodes { id body createdAt user { id name } parent { id user { name } } }
    pageInfo { hasNextPage endCursor }
   }
 }
}]]
local CREATE = [[mutation CommentCreate($input: CommentCreateInput!) {
 commentCreate(input: $input) { success comment { id } }
}]]
local EDIT = [[mutation CommentUpdate($id: String!, $input: CommentUpdateInput!) {
 commentUpdate(id: $id, input: $input) { success comment { id } }
}]]

local function load(id, before)
	local wait = nutria.storage.get("wait")
	if wait and wait > os.time() then
		return nil, pair("Linear has asked us to wait before reading this issue.", "Linear pide que esperemos antes de leer este issue.")
	end
	local data, why, answer = Api.graphql("Issue", QUERY, { id = id, before = before })
	if why == "limited" then
		nutria.storage.set("wait", Api.wait_after(answer, true))
	elseif why == "refused" then
		Account.refused(Account.account(), nutria.secrets.set_at("token"))
	end
	if not data or not data.issue then
		return nil, pair("Could not read issue details from Linear. Try Refresh.", "No se pudieron leer los detalles del issue. Pulsa Actualizar.")
	end
	return data.issue
end

local function action(key, title, handler, args)
	local icons = { comment = "plus", edit = "compose", reply = "arrow_up", older = "clock" }
	return { t = "action", key = key, title = title, icon = icons[key],
		action = { ["do"] = "ext.call", handler = handler, args = args } }
end

local function composer(id, target, edit, body)
	local title = if edit then pair("Edit comment", "Editar comentario") elseif target then pair("Reply", "Responder") else pair("Add comment", "Añadir comentario")
	return { t = "form", key = "comment", title = title, children = {
		{ t = "field", key = "body", name = "body", title = pair("Comment", "Comentario"),
			input = { kind = "textarea", value = body } },
	}, submit = { ["do"] = "ext.call", handler = "post_comment",
		args = { issue = id, parent = target, edit = edit, id = edit or Ids.new_id() } }, submit_title = Words.save }
end

local function append(children, issue, before)
	local node, why = load(issue.id, before)
	if not node then
		table.insert(children, { t = "item", key = "discussion_error", title = why })
		return
	end
	Fields.append(children, node)
	Links.append(children, node)
	local thread = {}
	table.insert(children, { t = "section", key = "comments", title = pair("Comments", "Comentarios"), children = thread })
	local comments = Api.nodes_of(node.comments)
	local info = node.comments and node.comments.pageInfo
	if info and info.hasNextPage then
		table.insert(thread, action("older", pair("Earlier comments", "Comentarios anteriores"), "open",
			{ issue = issue.id, before = info.endCursor }))
	end
	table.sort(comments, function(a, b) return a.createdAt < b.createdAt end)
	for n, c in comments do
		local parent = c.parent and c.parent.id
		local name = c.user and c.user.name
		local author = name or "Former member"
		local spanish = name or "Antiguo miembro"
		local replyTo = parent and c.parent.user and c.parent.user.name
		local args = { issue = issue.id, target = parent or c.id, before = before }
		local items = {
			{ t = "markdown", key = "body", text = (Text.first_bytes(c.body, 6000)) },
		}
		local buttons = { action("reply", pair("Reply", "Responder"), "compose", args) }
		if c.user and c.user.id == Account.account().id and #c.body <= 6000 then
			table.insert(buttons, action("edit", pair("Edit", "Editar"), "compose",
				{ issue = issue.id, edit = c.id, before = before }))
		end
		if #c.body > 6000 then
			table.insert(items, { t = "item", key = "cut", title = pair("Open in Linear to read the full comment.", "Abre Linear para leer el comentario completo.") })
		end
		table.insert(items, { t = "section", key = "buttons", row = true, children = buttons })
		table.insert(thread, { t = "section", key = `comment-{n}`,
			title = if replyTo then pair(`↳ {author} replied to {replyTo}`, `↳ {spanish} respondió a {replyTo}`)
				elseif parent then pair(`↳ {author} · Reply`, `↳ {spanish} · Respuesta`)
				else name or pair(author, spanish),
			children = items })
	end
	table.insert(thread, action("comment", pair("Add comment", "Añadir comentario"), "compose", { issue = issue.id }))
end

local function compose(input)
	local args = input.args
	local body
	if args.edit then
		local node, why = load(args.issue, args.before)
		if not node then return { notice = why.en } end
		for _, c in Api.nodes_of(node.comments) do
			if c.id == args.edit and c.user and c.user.id == Account.account().id then
				body = c.body
			end
		end
		if not body then return { notice = "Only your own comments can be edited." } end
	end
	return { tree = { t = "detail", title = pair("Discussion", "Conversación"),
		children = { composer(args.issue, args.target, args.edit, body) } } }
end

local function post(input)
	local args = input.args
	local body = input.values.body
	if Text.trimmed(body) == "" then return false, "Write a comment first." end
	if args.edit then
		return Write.write("CommentUpdate", EDIT, { id = args.edit, input = { body = body } },
			"commentUpdate", "comment")
	end
	return Write.write("CommentCreate", CREATE, { input = { id = args.id, issueId = args.issue,
		parentId = args.parent, body = body } }, "commentCreate", "comment")
end

return { append = append, compose = compose, post = post, load = load, action = action }
