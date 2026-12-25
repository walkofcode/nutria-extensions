# Nutria extensions

The extensions made for Nutria, an app for working with coding agents through a chat.

| Folder | Extension | What it does |
| -- | -- | -- |
| `changes/` | Changes | The files changed in a chat's folder, line by line |
| `linear/` | Linear | Your Linear issues in a panel, and Linear's tools for agents |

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
