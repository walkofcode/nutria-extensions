# Working on Nutria's extensions

Each folder is one extension, except `lib/`, the code they share. `README.md` says what is here
and how releases work.

## Ground rules

- **Everything here is public, from the first commit.** No real team, issue, person, email
  address, machine, workspace or local path in code, comments, tests, fixtures, commits or pull
  requests. Use invented placeholders with the same shape.
- **Describe Nutria on its own terms.** Never name the other products or projects this work
  takes ideas from. A service an extension talks to is named as what it is.
- **All code is written here.** Nothing is copied from other projects.
- **Do exactly what was asked.** If you see a better approach or a real risk, say it in one
  line; don't build it unasked.
- Bugs and requests are GitHub issues on this repository. Ids from any other tracker never
  appear in anything pushed.

## Secrets and releases

- The signing key lives only in the `publish` environment. Never print it, write it to a file or
  pass it on a command line.
- Never loosen the tag rule or the environment's tag patterns. No job that runs for a branch or a
  pull request asks for `publish`.
- A published tag is never moved, and a published version never changes: a fix is a new version.
- Actions used by a workflow are pinned to a full commit.

## Changes

- Tests come with every change. A new behaviour lands with the tests it needs; a bug gets a
  failing test before its fix. Never edit a test just to make it pass.
- A change to `lib/` reaches every extension that lists the module: run the library's tests and
  theirs. A module does only what any extension may, and keeps in storage only the keys its
  comment names.
- An extension asks only for the permissions it uses. A change that adds one says why.
- Source files stay within 1,000 lines and test files within 2,000. Split by meaning, never just
  to get under the number.
- Comments record decisions: a trade-off, a constraint, a non-obvious reason. Don't restate the
  code.
- Small commits, each one a whole change. The subject is an imperative sentence describing the
  behaviour; the body says why. Use a GitHub noreply address as the author. Never force-push.
