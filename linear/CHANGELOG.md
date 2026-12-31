# Linear

## 0.4.6

- The guide lists Linear’s current tools and shows how to read an issue with its comments. Use `linear/schema` for individual argument schemas.
- Calls and Manual approval checks now read a small index of names and read-only marks.

## 0.4.5

- Nothing changes in what Linear does. The pieces it has in common with other extensions now come from a library they share.
- Needs Nutria 0.2.4.

## 0.4.4

- In Manual, a change of issue state names the issue and the new state in the approval request.
- Needs Nutria 0.2.4.

## 0.4.3

- The "…" beside each file of a chat, which asked for an issue by its identifier, is gone. A file is attached from the issue itself, with "Attach file".
- Agents can give an attached file a title.
- Needs Nutria 0.2.2.

## 0.4.1

- Descriptions of up to about 120 KB are edited in the panel. A longer one says so and opens in Linear, as before.
- The buttons of the panel's forms say Search and Save instead of Submit.
- The guide for agents names the command of the Nutria they work in, so its examples also run in Nutria Canary.
- Needs Nutria 0.2.2.

## 0.4.0

- Use several workspaces at once: each is an account with its own key, issues and teams, and each project, group or all of Nutria chooses one.
- Setting a key says at once which workspace it reaches, as whom and with how many teams, or that Linear refuses it.
- Other teams are picked from a list instead of typed.
- Issues show on a board, a column for each state, or in a stacked list, and Linear remembers which you chose.
- Search all of Linear from the panel, by words in the title, project, milestone, state and assignee, and browse its projects, milestones, cycles, documents and teams.
- An issue shows its comments: add one, reply, or edit your own.
- Change an issue's title, description, project, milestone, cycle, labels, estimate and due date, and add sub-issues and relations to others.
- Attach a file you choose, up to 1 MiB, to an issue. For this Linear asks for two new permissions: to read the files you choose, and to reach storage.googleapis.com, where Linear keeps them.
- Agents can search issues, browse Linear and attach a file you chose without going through Linear's MCP server.
- Your issues are read every 15 seconds while the panel is open, instead of every minute.
- Reads in English or Spanish, following the language of each reader.
- Forgets what it kept about a chat when the chat is removed or its history is cleared.
- Needs Nutria 0.2.1.

## 0.3.1

- Linear no longer ties issues to chats: Start chat, the offers to move an issue when a chat starts or closes, an issue's card and panel in a linked chat, and the comment proposed when a turn ends are gone.
- The panel lists your issues, and you read and change them there; orchestrators and their workers use Linear's tools.

## 0.3.0

- Agents reach Linear through Nutria, in any chat of a project it is on in, without anything added to Claude or Codex.

## 0.2.0

- Is installed and updated on its own, apart from Nutria.
- Each turn that ends proposes its own comment, also when two end close together.
- A turn heard again after a restart proposes the same comment, so it is never written twice.
- A second key that Linear refuses asks for you again, also when the first task was done or skipped.
