# Linear

Linear's MCP tools are reached through `linear/mcp`. Name the Linear tool and give
its arguments:

    {nutria} ext call linear/mcp --args '{"tool": "<name>", "args": {…}}'

Put a long body (a description, a comment) in a JSON file and pass it with `--args-file <path>`
instead of `--args`. The call prints what Linear answers, or fails with Linear's words.

- A call that changes something in Linear asks the user first when the chat is in Manual. Calls
  that only read don't.
- Nutria keeps the key; you never need it, and never ask for it.
- With several workspaces, a call acts as the one the user chose for this project:
  `{nutria} ext account list linear` says which.

The tools below are the ones Linear lists. Linear may add or change them: when a name is not
found, read this guide again with `{nutria} ext guide linear`.

For an issue discussion, call `linear/mcp` with `list_comments` and the issueId.
Use `save_comment` with issueId and body, adding parentId for a threaded reply or
the existing comment id for an edit. Check the listed schema before writing.

Read an issue with `get_issue`. Use `save_issue` through `linear/mcp` with its id
and only the changes to title, description, labels, project, milestone, cycle,
estimate or due date. Choose a milestone belonging to the selected project.

Use `get_issue` with relations included and `list_issues` with parentId for
sub-issues. Use `save_issue` with parentId for a child, or with blocks, blockedBy,
relatedTo or duplicateOf for links. These are calls through `linear/mcp`.

Search all visible issues with `{nutria} ext call linear/search --args '{"text":"map","mine":true}'`.
Optional project and milestone take names. State accepts a workflow name or triage,
started, unstarted, backlog, completed, canceled or all. Pass pageInfo.endCursor
as after for the next page when hasNextPage is true.

Use `linear/board` with the search arguments to group results by state. Browse with
`linear/projects`, `linear/milestones`, `linear/cycles`, `linear/documents` or
`linear/teams`. Each accepts an optional after cursor. Pass a document id as `id` to read it with `linear/documents`. Documents are read-only.

Attach only a file the user chose with
`{nutria} ext call linear/attach --args '{"issue":"ENG-42"}' --file <attachment-id>`.
An optional title names it in the issue. The file can be up to 1 MiB. A terminal user names its chat with `--chat` or passes a
local path without `--chat`. Manual asks before upload.
