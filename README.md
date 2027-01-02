# Day Dot

A small white dot in a black bump on the edge of every screen of your Mac. Move to it and it opens into your day.

![Day Dot](docs/day-dot.png)

- **Now playing.** Click the top ring to play or pause whatever the Mac is playing. Its card has the song, previous and next.
- **Focus timer.** 25 minutes, then a 5 minute break, and a long break after four. Click the ring to start or pause.
- **Top 3, quick tasks and reminders.** Hover a ring for its list, click a row to tick it off. Green means done. The dot turns orange for an hour when a reminder is due.
- **AI usage.** How much of your Claude Code and Codex limits you have used, and when they reset.
- **Token cost.** What your Claude Code and Codex use on this Mac would cost at the published pay-per-use prices: today, 7 days and 30 days, per model. It is an estimate, not a bill. The ring can show today's cost instead of the limit.
- **Pins.** Pin a card to keep it on a screen. Each screen has its own pin, side, height and choice of rings, or can keep the whole bar open.

The day changes at 04:00: finished tasks leave, the rest carry over, reminders untick.

## Install

You need macOS 14 or later and Apple's command line tools from Xcode 16 or later (`xcode-select --install`).

```sh
git clone https://github.com/HimRossi/day-dot.git
cd day-dot
./build.sh
cp -R "build/Day Dot.app" /Applications/
open "/Applications/Day Dot.app"
```

Everything else is in the gear, including Quit and opening at login. Opening the app again brings up its settings.

There is no ready-made download: the app is not registered with Apple, so a downloaded copy would be blocked. Building it yourself avoids that.

To remove it, quit, delete the app, and delete `~/Library/Application Support/Day Dot`.

## Let Claude edit your lists

Day Dot can be a tool for Claude on the same Mac, so you can say "add call the bank to my quick tasks" or "remind me to stretch at 15:00". For Claude Code:

```sh
claude mcp add --scope user day-dot -- "/Applications/Day Dot.app/Contents/MacOS/DayDot" mcp
```

For the Claude desktop app, add this under `mcpServers` in `~/Library/Application Support/Claude/claude_desktop_config.json` and open Claude again:

```json
"day-dot": { "command": "/Applications/Day Dot.app/Contents/MacOS/DayDot", "args": ["mcp"] }
```

Claude can read, add, edit, tick off and remove tasks and reminders. It cannot reach anything else in the app. Claude on the web or a phone cannot use it, because the lists stay on your Mac. To stop, run `claude mcp remove --scope user day-dot`.

## Privacy and security

- Your lists are one plain text file on your Mac, `~/Library/Application Support/Day Dot/day.json`, readable only by your user account.
- The app makes no internet connections of its own and has no tracking.
- For AI usage it starts the `claude` and `codex` tools you already have and asks for their limits. They go online with their own sign-in. Day Dot never reads that sign-in and sends no AI message. Hide the AI ring on every screen and they are never started.
- For token cost it goes through the session records Claude Code and Codex keep on your Mac (`~/.claude/projects` and `~/.codex/sessions`, last 30 days) and takes only the model, the time and the token counts. It keeps the totals in `costs.plist` next to your lists, never the text of a conversation, and sends nothing. Hide the AI ring on every screen and the records are never read.
- Now playing uses a part of macOS that Apple does not document, through a small library loaded by the Mac's own `perl`. An update to macOS could stop it working. Song names stay in memory and are never saved.
- Claude can only reach your lists if you add the connection above. It works inside your user account, with nothing listening on the network. What Claude reads from your lists goes to Anthropic as part of that conversation.
- It needs no special permissions. It follows the pointer's position so it knows when to open, and never watches what you type in other apps.
- The app is not sandboxed, because it has to start the tools above.

Found a security problem? Please use "Report a vulnerability" under the Security tab rather than a public issue.

## For developers

`swift test` runs the tests. `DAYDOT_DIR=$(mktemp -d) DAYDOT_CHECK=drive "build/Day Dot.app/Contents/MacOS/DayDot"` checks the real app with a pretend pointer. It takes the keyboard for a moment, so run it while nobody is typing.

Made by [HimRossi](https://github.com/HimRossi).

Licensed under the [GNU GPL, version 3](LICENSE).
