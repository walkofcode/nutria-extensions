# Nutria extensions

The extensions made for Nutria, an app for working with coding agents through a chat.

| Folder | Extension | What it does |
| -- | -- | -- |
| `changes/` | Changes | The files changed in a chat's folder, line by line |
| `linear/` | Linear | Your Linear issues in a panel, and Linear's tools for agents |
| `schedule/` | Schedule | Starts a session by itself at the hours you choose, with a history of how each went |
| `voice/` | Voice | Dictation in every text box, with a private history |

Each folder holds one extension: its `extension.toml`, its Luau files, its `CHANGELOG.md` and its
tests. Each extension has its own version. `lib/` holds the code they share.

## Working on one

`nutria-ext` checks, tests and packs an extension with the code Nutria itself reads extensions
with. Get the release named in `.github/actions/setup/nutria-ext` (Apple silicon; its SHA-256 is
beside the name), then:

```
nutria-ext check linear --library lib --first     # it can be published: its manifest, version and handlers
nutria-ext test linear --library lib              # runs linear/tests/*.luau
nutria-ext pack linear --library lib --out out    # writes the package
```

`check` compares with the last list published: give it with `--list extensions.list`, or say
`--first` to leave that out. A test is a Luau function given `t`: it starts the extension in
Nutria's own host, says what the world answers it, and reads what it did. A file in `tests/` whose
name starts with `_` holds what the others share. No test reaches the network.

Every pull request runs the library's tests, and `check` and `test` on every extension.

## What an extension can lose

Nutria runs each extension's code in a process of its own, and that process can stop at any
moment: a fault, a limit, an update of Nutria, the Mac going down. Nutria starts it again, after
one second and then after five. The third time in ten minutes turns the extension off.

Variables are gone when it stops, and so is whatever a handler was in the middle of. What stays
is what you put in `nutria.storage`, your settings and secrets, your private files, and what
Nutria itself still has to tell you:

| What | Told again |
| -- | -- |
| A recording | At each start of the process and at the next recording, until your handler returns that recording's `id` |
| The end of a program | At each start of the process, until your handler ends without an error |
| How a session it started ended | At each start of the process, until your handler ends without an error |
| A job that was running | Not told again: it counts as a failed run, and the next is at its time |

So keep what you were given before you answer, key it by its id, and expect to be told the same
thing twice. A handler that writes in several steps can stop between any two of them: write so
the next start can go on from there. `voice/queue.luau` does, and `voice/tests/recovery.luau`
stops it in the middle.

## Recordings, private files, programs and jobs

These need Nutria 0.2.5 or newer: say so in `placement.requires`. An extension that asks for
`capture`, `files` or `programs` cannot have `[accounts]`.

### `capture`: a button that records

```toml
[placement]
mode = "every"                  # needed: a recording goes to the machine that has the chat

[permissions]
capture = ["audio"]
files = { limit_mb = 2048 }     # where the recordings are kept

[[contributes.capture]]
id = "dictate"
kind = "audio"
title = { en = "Dictate", es = "Dictar" }
run = "receive"
max_minutes = 30                # 1 to 60
```

The app draws the button, records, and delivers the file. `run` is then called with `id`, `file`,
`destination`, `seconds`, `created` and, when it is known, `chat_title`. Return `id` once you have
it written down. Answer the box it came from when you can, from any handler:

- `nutria.captures.text(id, text)` puts the text in it. An empty text says there were no words.
- `nutria.captures.say(id, message)` says how it is going.
- `nutria.captures.fail(id, { message = …, retry = true })` says what went wrong. With
  `retry = false` it is over.

### `files`: files of the extension's own

`limit_mb` is 1 to 10240, and the person sees it before installing. `nutria.files.list()`,
`info(id)`, `usage()` and `delete(id)` are all a script can do: it never reads the bytes. A
program gets a file by its id, and a panel plays one with
`{ t = "audio", file = id, seconds = 42, label = …, fallback = … }`. An app too old for it shows
the `fallback` instead. Nothing is read until the person presses play.

Files are kept by project: `nutria.projects()` gives each one's `id`, `project` (its name now) and
`enabled`. Keep what you store by that id, which a rename does not change.

Files are not in Nutria's backups, and your storage is. After a restore a file can be missing, so
ask before you use one. Uninstalling deletes them, and so does removing their project.

### `programs`: an app it may run

```toml
[permissions]
programs = ["sample"]

[[programs]]
id = "sample"
name = "Sample"
app = { identifier = "org.example.sample", team = "TEAMID1234", file = "Contents/MacOS/sample" }
minutes = 30
calls = [["read", "--json", "{file}"], ["read", "--json", "--language", "{word}", "{file}"]]
```

The person approves exactly this, and any change asks again. Nutria finds the app by its
identifier, checks that this team signed it, and gives it only one of these calls. `{file}` is one
of your private files. `{word}` is 1 to 64 letters, digits, `.`, `_` or `-`, and does not start
with `-`.

`nutria.programs.start({ id = "sample", call = 1, file = file, words = {}, tag = tag, done = "finished" })`
answers `started` or `busy`, and nothing else. An extension runs one at a time and a machine two.
There is no line in Nutria: keep your own, and try again from a job.

The handler named in `done` gets `tag`, `code`, `stdout`, `stderr` and `ended`:

| `ended` | What happened |
| -- | -- |
| `finished` | It ended by itself, with `code` |
| `too_long` | It went over `minutes` |
| `missing` | The app is not here, another team signed it, or it could not be started. `start` had answered `started` |
| `interrupted` | Nutria was updated or stopped, or the extension has another version now |

The program goes on when only your process stops.

### `remember`: a job that keeps its time

A job runs when Nutria starts and then every so often. With `remember = true` it counts from its
last run instead, by the clock on the wall, through restarts and sleep. Its handler also gets
`last` and `late`. Runs that were missed happen once.

### `for = "user"`: a tool agents cannot use

A tool with `for = "user"` is not in the agents' guide, and an agent that calls it is refused.
Everything a shared panel publishes can be read by any agent, so publish only a way in and draw
what is private for the window that opened it. Voice's panel does.

## Sessions it starts

An extension can start sessions by itself. These need Nutria 0.2.6 or newer: say so in
`placement.requires`. `schedule/` is the example to read.

```toml
[permissions]
chats = ["start"]

[[hooks]]
event = "chat.settled"
run = "settled"
```

```lua
local answer = nutria.chats.start({
	project = project.id,          -- from nutria.projects()
	title = "Check the links",
	message = "Look for broken links in docs/ and list them.",
	once = "links:2030-01-31",     -- the occasion: asked twice, it is the same session
	due = 1896080400,              -- the hour it was for, in Unix seconds
})
```

`agent`, `model`, `effort`, `mode` (`manual` or `auto`) and `worktree` are the project's unless
given. `nutria.chats.choices(project.id)` lists what can be chosen there and what the project
uses. The mode never goes over the project's, and never over Auto.

The answer is `{ chat = … }`, or a `code` with its `reason`:

| `code` | What it means |
| -- | -- |
| `open_limit` | As many of its sessions as the machine allows are under way or wait for an answer |
| `day_limit` | It started as many as the machine allows in 24 hours. `retry_at` says when there is room |
| `held` | A backup was restored, and the person has not chosen Continue |
| `before_restore` | `due` is before that Continue, at `continued_at`. Leave it out: it may have run already |
| `project` | The project is gone, or the extension is off there |
| `mode`, `agent` | The project does not allow that mode, or that agent or model is not available |

The limits are 3 at once and 20 in 24 hours for the whole machine. The person changes them in the
extension's settings, so read the answer and never count on a number. A session that failed gives
its place back while it is still open. One that waits for an answer keeps it.

Nobody is looking at a session that starts by itself. Say so in `message`, ask for questions in a
form, and ask for a last message that can be read as a summary. It can have workers, and cannot
start another orchestrator.

### How it ended

The handler of `chat.settled` gets `chat`, `once`, `how` and `said`, the start of its last message:

| `how` | What happened |
| -- | -- |
| `needs_you` | It asked something. It is told again when it goes on and ends |
| `finished` | It and its workers have been quiet for half a minute, and its last turn ended well |
| `failed` | Its last turn did not end well, or it could not be started |
| `closed` | It was closed or removed before it ended |

`nutria.chats.close({ chat = chat })` closes one that finished, with its workers. It answers
`false` when it did not: the person wrote in it, so it is theirs, or something in it goes on. An
answer to what it asked is not writing in it.

### Stopping halfway

Your process can stop between any two lines, so write the occasion in `nutria.storage` before you
call `start`, and use the same `once` when you try again. Keep how it ended before you close it.
Each of those can then be done twice and still give one session, closed once.

`nutria.storage.replace(key, was, value)` writes only if the value is still `was`, which is what
keeps two handlers from undoing each other. `nutria.time.at(seconds)` gives a moment in the
machine's own time zone. `nutria.time.of({ year, month, day, hour, minute })` gives the moment of a
local hour, and says when a change of the clock skipped it or repeats it.

## The library

| Module | What it does |
| -- | -- |
| `ids` | Makes ids, uuid v4 |
| `json` | Reads and writes JSON |
| `pages` | Draws a list by pages, and publishes a tree only when it changed |
| `text` | Cuts text by bytes or characters, trims it, and reads a time |
| `words` | Words in the two languages Nutria speaks |

An extension lists the modules it uses in its `library.toml`, `modules = ["json", "text"]`, and
requires each as `./lib/json`. `nutria-ext` copies them into the package's `lib/`, so a package is
whole: Nutria signs, approves and runs it with the modules it was packed with, and one gets no
permission its extension doesn't have. The list says exactly what the code requires, with the
modules those require: `nutria-ext` refuses one missing and one too many, and a `lib/` of the
extension's own.

The library has no version. Changing it publishes nothing: each extension takes it as it is at the
tag of its next version, and until then `check` says which modules changed since its last one,
given that package with `--last-package`.

Its tests are those of `lib/tests/example`, an extension that uses every module and is never
published: `nutria-ext test lib/tests/example --library lib`. A module comes here when two
extensions use it, or one does and the next is agreed.

When a module has a fault, `grep -l '"json"' */library.toml` names the extensions that carry it,
and `git grep '"json"' <tag> -- '*/library.toml'` says it of a published version. Fix the module,
publish a new version of each of them, and withdraw the ones it makes unsafe.

## Releases

A release is a tag on `main`: `changes-v<version>`, `linear-v<version>`, or `list-<date>-<n>` for
a new list with no new package. Only maintainers can create, move or delete tags, and a published
tag is never moved.

To publish a version, raise `version` in its `extension.toml`, say what changed in its
`CHANGELOG.md`, and tag the commit once it is on `main`. Push one tag at a time, and wait for its
run to end.

To withdraw a version, add it to `withdrawn.toml` with why, and push a `list-<date>-<n>` tag.
Nutria stops offering it and says why to whoever has it.

Every release carries `extensions.list`, the list of every version published, and Nutria reads
the one of the latest release. Its first line holds an ed25519 signature of the rest, made with a
key used for nothing else. The private half is a secret of this repository's `publish`
environment, which only those tags can use: a branch or a pull request cannot read it. The public
half is `keys/extensions.pub`: 32 bytes, in hexadecimal. Each list has a number above the one
before it, so an old one can't be passed off as the newest.

Releases are immutable: once published, neither their files nor their tag change. A bad version is
withdrawn and followed by another, never replaced. Releases of `nutria-ext` are prereleases, so
they are never the latest.

Adding an extension also means adding its tag pattern to the `publish` environment and to
`.github/workflows/publish.yml`.

## License

MIT. See [LICENSE](LICENSE).
