# Voice

Open **Voice** in a project's side panel and choose **Open the history**. Search by words or
open a recording to play it, copy the text or put it in the message box. Use **Search older**
to keep looking. **Project options** includes deletion of the whole project's history.

[Hex](https://github.com/anomalyco/hex) runs on the Mac that hosts the project. Leave the model
and language blank to use its defaults, or enter a model identifier and a language code such
as `es`. After three failed attempts, choose **Transcribe again**. If Hex is unavailable,
you can still open the history.

Voice requests audio capture to receive dictation, private files to keep up to 2 GB of audio,
and permission to run Hex. Audio expires after 30 days by default. Choose 7, 30 or 90 days,
or 0 to keep it indefinitely. Failed recordings stay available for retry. Text stays until you
delete it. A warning at about 80% of the 16 MiB storage limit offers to remove the oldest month.

After you restore a backup, recordings newer than it stay in the history without their text:
open one and choose **Transcribe again**. The text of older recordings comes back with the backup,
which holds no audio.

## Terminal

Use `ext call voice/list --args '{"project":"sample"}'` with your Nutria CLI. Each of the five
tools requires a project. Only the user can call them.

- `list` returns entries and an optional `after` cursor for the next page.
- `search` takes `text` and the same optional `after` cursor.
- `read` and `transcribe` take the recording's `id`.
- `delete` requires `confirm` set to true and a `what` value. Use `audio` or `recording` with an
  `id` for one entry, or `oldest` or `project` for the oldest month or entire project.

Agents see the invitation to open the history. Nutria gives them no access to the recordings
or transcripts through these tools. An agent with unrestricted access to local files can still
read files on the machine.
