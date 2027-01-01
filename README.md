# Day Dot

A small white dot on the edge of every screen of your Mac. Move to it and it opens into your day.

![Day Dot](docs/day-dot.png)

- **Now playing.** Click the top ring to play or pause whatever the Mac is playing. Its card has the song, previous and next.
- **Focus timer.** 25 minutes, then a 5 minute break, and a long break after four. Click the ring to start or pause.
- **Top 3, quick tasks and reminders.** Hover a ring for its list, click a row to tick it off. Green means done. The dot turns orange for an hour when a reminder is due.
- **AI usage.** How much of your Claude Code and Codex limits you have used, and when they reset.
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

## Privacy and security

- Your lists are one plain text file on your Mac, `~/Library/Application Support/Day Dot/day.json`, readable only by your user account.
- The app makes no internet connections of its own and has no tracking.
- For AI usage it starts the `claude` and `codex` tools you already have and asks for their limits. They go online with their own sign-in. Day Dot never reads that sign-in and sends no AI message. Hide the AI ring on every screen and they are never started.
- Now playing uses a part of macOS that Apple does not document, through a small library loaded by the Mac's own `perl`. An update to macOS could stop it working. Song names stay in memory and are never saved.
- It needs no special permissions. It follows the pointer's position so it knows when to open, and never watches what you type in other apps.
- The app is not sandboxed, because it has to start the tools above.

Found a security problem? Please use "Report a vulnerability" under the Security tab rather than a public issue.

## For developers

`swift test` runs the tests. `DAYDOT_DIR=$(mktemp -d) DAYDOT_CHECK=drive "build/Day Dot.app/Contents/MacOS/DayDot"` checks the real app with a pretend pointer. It takes the keyboard for a moment, so run it while nobody is typing.

## Credits

- The idea: [FocusBar](https://github.com/liamthomas9000/focusbar-oss) (MIT).
- How to read now playing and the Claude limits: [Vorssaint](https://github.com/vorssaint/vorssaint-utils) (GPL-3.0). Day Dot's own versions follow its approach closely, so Day Dot uses the same licence.
- The look: inspired by a concept by Benjamin Zehrfeldt.
- Design checked with [apple-design-skill](https://github.com/dickwu/apple-design-skill).
- Logos from [Simple Icons](https://simpleicons.org). Claude is a trademark of Anthropic, Codex and the OpenAI logo of OpenAI, Spotify of Spotify. Day Dot is not connected to any of them.

Licensed under the [GNU GPL, version 3](LICENSE).
