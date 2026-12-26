# Schedule

Open **Scheduled** in a project's side panel and choose **Open**. Write what you want done and at
which hours, and Nutria starts that session by itself, with nobody looking. Each machine has its
own list, with the tasks of every project it holds that has Schedule on, and runs them in its own
local time, which the form shows.

A task runs on some days of the week at one or more hours, every so many hours, one day of the
month, or once. Its agent, model, effort and mode are the project's unless you choose others.

## How a run ends

- **It finishes:** its last message is kept as its summary, and the session closes. If you wrote in
  it, it stays open.
- **It needs an answer:** it stays open and waits in Needs you.
- **It fails:** it stays open, and a line in Needs you names the task. After three failures in a
  row the task is turned off.

A run is left out, and the history says why, when the one before it has not ended, when the
machine has had three of these sessions under way for an hour, or when 20 started in 24 hours.
Both limits are the machine's, and you can change them in the extension's settings. A run that waits
for a place is also left out if you give the task another time or project.

If the machine was off, a missed run happens once when it is back, however many were missed. A
task can leave out a run that is more than an hour late. After you restore a backup nothing starts
until you choose **Continue** in Nutria, and what was due before that is written as skipped.

The history holds the last 50 runs of each task. When all of it takes more than 8 MiB, the oldest
summaries go first.

A run still going after a day is said once in Needs you, since the task does not start again until
its session ends.

## Terminal and agents

Use `ext call schedule/list` with your Nutria CLI, and `show`, `add`, `edit`, `pause`, `resume`,
`run` and `remove` the same way. `resume` and `run` take the `version` that `show` prints, so what
starts is what you read.

    ext call schedule/add --args '{"project":"sample","name":"Check the links","text":"Look for broken links in docs/ and list them.","when":{"kind":"days","days":["mon","thu"],"at":["08:00"]}}'

An agent reaches only the tasks of its session's project, and of one that came from another
project only the runs it had since. One that it adds, changes or resumes
waits until you read it and turn it on in the section. It can pause or remove a task, and never
run one. Agents see only the way into the section and whether something there waits for you.

A task and its history are in Nutria's backups. Removing the extension deletes them.
