local Api = require("./api")

local upload = [[mutation FileUpload($type: String!, $name: String!, $size: Int!) {
	fileUpload(contentType: $type, filename: $name, size: $size) {
		success uploadFile { uploadUrl assetUrl headers { key value } }
	}
}]]
local attach = [[mutation Attach($input: AttachmentCreateInput!) {
	attachmentCreate(input: $input) { success attachment { id url } }
}]]
local types = { png = "image/png", jpg = "image/jpeg", jpeg = "image/jpeg", gif = "image/gif",
	webp = "image/webp", pdf = "application/pdf", txt = "text/plain", log = "text/plain" }

return function(input)
	local file = input.file
	local title = input.args.title or file and file.name
	if not file then error("Choose a file to attach.", 0) end
	-- Resolve the identifier before creating a storage object for it.
	local read, why = Api.graphql("Issue", Api.ISSUE_QUERY, { id = input.args.issue })
	local issue = read and read.issue
	if not issue then error(`Cannot find the issue ({why or "not found"}).`, 0) end
	local mime = types[string.match(string.lower(file.name), "%.([%w]+)$") or ""] or "application/octet-stream"
	local padding = if string.sub(file.data, -2) == "==" then 2 elseif string.sub(file.data, -1) == "=" then 1 else 0
	local result, problem = Api.graphql("FileUpload", upload, {
		type = mime, name = file.name, size = #file.data / 4 * 3 - padding,
	})
	local slot = result and result.fileUpload
	local target = slot and slot.success and slot.uploadFile
	if not target then error(`Linear refused the upload ({problem or "no storage URL"}).`, 0) end
	if not string.match(target.uploadUrl, "^https://storage%.googleapis%.com/") then
		error("Linear returned an unsupported storage host.", 0)
	end
	local headers = { ["Content-Type"] = mime, ["Cache-Control"] = "public, max-age=31536000" }
	for _, header in target.headers or {} do
		if string.find(header.value, "{secret:", 1, true) then error("Invalid storage header.", 0) end
		headers[header.key] = header.value
	end
	local sent, answer = pcall(nutria.http.request, {
		method = "PUT", url = target.uploadUrl, headers = headers, body_base64 = file.data,
	})
	if not sent then error("Could not reach file storage.", 0) end
	if answer.status < 200 or answer.status >= 300 then error(`Upload failed (HTTP {answer.status}).`, 0) end
	local saved, reason = Api.graphql("Attach", attach, {
		input = { issueId = issue.id, title = title, url = target.assetUrl },
	})
	if not saved or not saved.attachmentCreate or not saved.attachmentCreate.success then
		error(`File uploaded but Linear could not attach it ({reason or "attachment refused"}).`, 0)
	end
	return `Attached {file.name} to {issue.identifier}`
end
