local Links = require("./links")
local Fields = require("./fields")
-- Read only the detail in front of the reader. A workspace sync never downloads comments.
local Api = require("./api")
local Account = require("./account")
local Write = require("./write")
local Text = require("./text")
local Ids = require("./ids")

local QUERY = [[query Issue($id: String!, $before: String) {
 issue(id: $id) {
   team { id } parent { id identifier title }
   children(first: 30) { nodes { id identifier title } }
   relations(first: 30) { nodes { type relatedIssue { id identifier title } } }
   inverseRelations(first: 30) { nodes { type issue { id identifier title } } }
   id estimate dueDate project { id name } projectMilestone { id name }
   cycle { id name number } labels(first: 50) { nodes { id name } }
   comments(last: 20, before: $before) {
    nodes { id body createdAt user { id name } parent { id } }
    pageInfo { hasPreviousPage startCursor }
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
		return nil, "Linear has asked us to wait before reading this issue."
	end
	local data, why, answer = Api.graphql("Issue", QUERY, { id = id, before = before })
	if why == "limited" then
		nutria.storage.set("wait", Api.wait_after(answer, true))
	elseif why == "refused" then
		Account.refused(Account.account(), nutria.secrets.set_at("token"))
	end
	if not data or not data.issue then
		return nil, "Could not read issue details from Linear. Try Refresh."
	end
	return data.issue
end

local function action(key, title, handler, args)
	return { t = "action", key = key, title = title,
		action = { ["do"] = "ext.call", handler = handler, args = args } }
end

local function composer(id, target, edit, body)
	local title = if edit then "Edit comment" elseif target then "Reply" else "Add comment"
	return { t = "form", key = "comment", title = title, children = {
		{ t = "field", key = "body", name = "body", title = "Comment",
			input = { kind = "textarea", value = body } },
	}, submit = { ["do"] = "ext.call", handler = "post_comment",
		args = { issue = id, parent = target, edit = edit, id = edit or Ids.new_id() } } }
end

local function append(children, issue, before)
	local node, why = load(issue.id, before)
	if not node then
		table.insert(children, { t = "item", key = "discussion_error", title = why })
		return
	end
	Fields.append(children, node)
	Links.append(children, node)
	local comments = Api.nodes_of(node.comments)
	local info = node.comments and node.comments.pageInfo
	if info and info.hasPreviousPage then
		table.insert(children, action("older", "Earlier comments", "open",
			{ issue = issue.id, before = info.startCursor }))
	end
	table.sort(comments, function(a, b) return a.createdAt < b.createdAt end)
	for n, c in comments do
		local parent = c.parent and c.parent.id
		local author = c.user and c.user.name or "Former member"
		local args = { issue = issue.id, target = parent or c.id, before = before }
		local items = {
			{ t = "markdown", key = "body", text = (Text.first_bytes(c.body, 6000)) },
			action("reply", "Reply", "compose", args),
		}
		if c.user and c.user.id == Account.account().id and #c.body <= 6000 then
			table.insert(items, action("edit", "Edit", "compose",
				{ issue = issue.id, edit = c.id, before = before }))
		end
		table.insert(children, { t = "section", key = `comment-{n}`,
			title = if parent then `↳ {author} · Reply` else author, children = items })
	end
	table.insert(children, composer(issue.id))
end

local function compose(input)
	local args = input.args
	local body
	if args.edit then
		local node, why = load(args.issue, args.before)
		if not node then return { notice = why } end
		for _, c in Api.nodes_of(node.comments) do
			if c.id == args.edit and c.user and c.user.id == Account.account().id then
				body = c.body
			end
		end
		if not body then return { notice = "Only your own comments can be edited." } end
	end
	return { tree = { t = "detail", title = "Discussion",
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
