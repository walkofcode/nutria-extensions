Schedule starts a session by itself at the hours the user chose. Each machine has its own list,
and you see only the tasks of the project your session is in.

A task you add, change or resume waits until the user reads it and turns it on in the
**Scheduled** section. Tell them so. You can pause or remove one, and you can't run one.

    {nutria} ext call schedule/list
    {nutria} ext call schedule/show --args '{"id":"t1"}'
    {nutria} ext call schedule/add --args '{"name":"Check the links","text":"Look for broken links in docs/ and list them.","when":{"kind":"days","days":["mon","thu"],"at":["08:00"]}}'
    {nutria} ext call schedule/edit --args '{"id":"t1","when":{"kind":"every","hours":6,"first":"08:00"}}'
    {nutria} ext call schedule/pause --args '{"id":"t1"}'
    {nutria} ext call schedule/resume --args '{"id":"t1"}'
    {nutria} ext call schedule/remove --args '{"id":"t1"}'

`when` is one of these, in the machine's own hour:

- `{"kind":"days","days":["mon"],"at":["08:00","14:30"]}`: without `days`, every day.
- `{"kind":"every","hours":4,"first":"08:00"}`: every so many hours.
- `{"kind":"month","day":31,"at":"08:00"}`: the last day when the month is shorter.
- `{"kind":"once","date":"2030-01-31","at":"08:00"}`

`agent`, `model`, `effort`, `mode` (`manual` or `auto`) and `worktree` are the project's unless
given, and an empty text gives them back to it. `late` is `run` (once, when the machine is back)
or `skip` (left out when it is over an hour late).

Write the text for a session that knows nothing of yours: it starts with nobody looking and only
that text to go by.
