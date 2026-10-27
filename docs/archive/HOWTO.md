# Updating the chat archive

This explains how to add new turns from the D32Next project chat to the
Markdown archive in this folder. Follow it as written; you don't need any other
context.

## Files

- `STATE`: `key=value` lines. They give the chat id, the archive file, the last
  turn number already archived (`last_turn_archived`) and the page token to
  resume from (`next_page_token`).
- `chat-2026-10-25_27.md`: the archive for 25–27 Oct 2026. When an archive file
  passes about 300 KB, or a new phase of the project starts, begin a new file
  (`chat-<first date>_<last date>.md`) with the same title/preface style and
  point `archive_file` in `STATE` at it.

## How the API pages

Read the chat with `mcp__claude_ai__read_conversation`. If it's deferred, load
it with ToolSearch `select:mcp__claude_ai__read_conversation`. Pass:

- `conversation_id` = `chat_id` from `STATE`. Never use `"current"`, which means
  your own conversation.
- `page_token` = `next_page_token` from `STATE`
- `max_turns` = 50

Tokens have the form `t<N>`, meaning "start at turn N". Pages are capped by
size, so one page may hold only one turn. Keep calling with the returned
`next_page_token` until a page comes back without one. If you pass a token
beyond the last turn, the API returns the last existing turn again. Skip any
turn whose number is `<= last_turn_archived`.

A very long turn can come back cut off: its page ends in `<truncated/>` and
the next page starts with the next turn. If that happens, archive what you got
and add the line `_(the source archive cuts this turn off here; the rest of it
could not be read)_`. Turn 5 is one example.

The last archived turn may still have been in progress when it was archived.
Re-read turn `last_turn_archived` (use token `t<last_turn_archived>`). If it now
has more content than the archive, replace that turn's section in the file
before appending.

## Format (match the existing file)

- One section per turn, numbered with the source's turn index:
  - `## <n>. User — <Day YYYY-MM-DD HH:MM>`. Take the time from the "Message
    sent at ..." system reminder.
  - `## <n>. Claude`.
- User text verbatim. Remove every `<system-reminder>` block. Where one carries
  meaning, replace it with a short italic note, e.g. `_(container restarted;
  agents stopped)_`, `_(scheduled watchdog check-in, 01:59)_` or `_(folder
  connected: ...)_`.
- Claude's prose verbatim, including tables, lists and code blocks.
- Each tool call becomes a single italic line naming the tool and its purpose,
  e.g. `_[device_bash: list the Resources folder]_` or `_[Agent (background):
  DragonDOS WD2797 core]_`. Never copy commands, file contents, agent prompts
  or tool outputs.
- Agent reports (task notifications, "Another Claude session sent a message",
  subagent hand-back text): when the report text appears in the chat, include
  it verbatim under `### Agent report: <topic>`. If only Claude's summary of the
  report is present, add a short italic marker such as `_(DragonDOS agent
  finished)_` at the top of Claude's turn.
- Automated notifications (watchdog, task-notification) become one italic line.
- An empty turn becomes a single italic note, e.g. `_(empty turn; the session
  paused here, apparently at a usage limit)_`. Omit turns 0–1 (session setup).
- Unescape HTML entities: `&lt;` becomes `<`, `&gt;` becomes `>`, `&amp;`
  becomes `&`.
- Leave a blank line after each section.

## Procedure

1. Read `STATE`.
2. Page from `next_page_token` as described above. After each page, append
   the new turns to `archive_file` straight away (e.g. `cat >> file <<'EOF'`
   with a quoted delimiter), so you never hold the whole chat in context.
3. Check the result: the section numbers must be continuous with the previous
   last turn, and `grep -c '&lt;\|&gt;\|&amp;'` must report no leftover
   entities.
4. Update `STATE`:
   - `last_turn_archived` = the highest turn appended;
   - `next_page_token` = `t<last_turn_archived + 1>`;
   - `source_updated_at` = the chat's `updated_at`;
   - `archived_at` = today's date.
5. Commit only the archive files:
   `git -C /home/claude/d32next add docs/archive && git -C /home/claude/d32next commit -m "Chat archive: turns <a>-<b>"`.
   If `.git/index.lock` exists, another agent is committing: wait a few
   seconds and retry.
6. Report: the turns added, the new file size, and any turns that were cut off
   or couldn't be read.

## Agent briefs and reports

The chat does not store sub-agent reports. Regenerate them (whole file, any
time) from the agent transcripts:

    python3 tools/archive_agents.py /tmp/claude-0/-home-claude/3329d2a9-4c5e-5b8c-b009-5d86c763870f/tasks docs/archive/agent-reports.md

Transcripts live in the session's task directory; if a new session uses a
different directory, run the script on that one and merge by hand (keep the
existing file's earlier sections).
