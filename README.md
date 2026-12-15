# Nutria extensions

The extensions made for Nutria, an app for working with coding agents through a chat.

| Folder | Extension | Status |
| -- | -- | -- |
| `changes/` | Changes | Not published yet |
| `linear/` | Linear | Not published yet |

Each folder will hold one extension: its `extension.toml`, its Luau files and its changelog.
Each extension has its own version.

## Releases

A release is a tag: `changes-v<version>`, `linear-v<version>`, or `list-<date>-<n>` for a new
list of extensions with no new package. Only maintainers can create, move or delete tags, and
a published tag is never moved.

Releases are signed with an ed25519 key used for nothing else. The private half is a secret of
this repository's `publish` environment, which only those tags can use: a branch or a pull
request cannot read it. The public half is `keys/extensions.pub`: 32 bytes, in hexadecimal.

Adding an extension also means adding its tag pattern to the `publish` environment.

## License

MIT. See [LICENSE](LICENSE).
