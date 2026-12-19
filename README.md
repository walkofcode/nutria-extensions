# Nutria extensions

The extensions made for Nutria, an app for working with coding agents through a chat.

| Folder | Extension | What it does |
| -- | -- | -- |
| `changes/` | Changes | The files changed in a chat's folder, line by line |
| `linear/` | Linear | Your Linear issues in a panel, and Linear's tools for agents |

Each folder holds one extension: its `extension.toml`, its Luau files, its `CHANGELOG.md` and its
tests. Each extension has its own version.

## Working on one

`nutria-ext` checks, tests and packs an extension with the code Nutria itself reads extensions
with. Get the release named in `.github/actions/setup/nutria-ext` (Apple silicon; its SHA-256 is
beside the name), then:

```
nutria-ext check linear --first     # it can be published: its manifest, version and handlers
nutria-ext test linear              # runs linear/tests/*.luau
nutria-ext pack linear --out out    # writes the package
```

`check` compares with the last list published: give it with `--list extensions.list`, or say
`--first` to leave that out. A test is a Luau function given `t`: it starts the extension in
Nutria's own host, says what the world answers it, and reads what it did. A file in `tests/` whose
name starts with `_` holds what the others share. No test reaches the network.

Every pull request runs `check` and `test` on every extension.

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
