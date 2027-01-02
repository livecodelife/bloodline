# Bloodline for the Mac

A Mac app for talking to a Claude Code agent. Hex turns your speech into text and Kokoro speaks the answers, both on this
Mac. The text goes to Claude.

Install it with the line in the [main README](../README.md#install-the-mac-app). It needs a Mac with Apple silicon, macOS
15 or later, Claude Code, and [Hex](https://anoma.ly/hex) to hear you. Without Hex you can type. Without the Kokoro voice
it uses the Mac's own.

## Using it

Open Bloodline, join, and talk. Pause to send, talk over the agent to interrupt it, and press **Leave** to hang up.

Opening the app shows your recent calls. Click one to pick it up again. **Delete** puts a call in the Trash, but not
Claude Code's own copy of the session.

**An agent that is already open.** Press **Connect an agent** and paste what it shows into a session on this Mac, in Claude
Code, Codex or another agent that can run commands. That session itself joins, with everything it knows, and the call
starts. No copy is made: it works where it was, and its permission prompts show up there and not on the call. Nothing goes
through a server. `bin/on-call` is how it listens, speaks and uses the board. If it leaves, the same line brings it back.

From a terminal:

    bloodline                 # a new agent in this folder joins the call
    bloodline ~/some/folder   # a new agent there
    bloodline --resume ID     # a copy of an earlier Claude Code session

The installer puts this command in `~/.local/bin`. Run by a Claude Code session, it brings a copy of that session onto
the call. One agent is on the line at a time; a new one takes over.

**Permission.** The agent runs in your default permission mode, or auto if you have not set one. Actions that need your
permission wait for Allow or Deny. You can always say "deny". Saying "allow" works only for harmless actions, such as
listing files or reading a web page; the list is `low_risk` in `speech.blood`. Everything else needs a click.

**Button to talk** keeps the microphone closed until you press the headset's play button, or Talk. It plays a tone when
the microphone is on, and closes it once your turn is sent. Bluetooth headsets send that button only while their
microphone is closed, so it can start a turn but not end one.

**Spoken replies** turns the voice off. Replies are then only shown, and allowing an action takes a click, since you did
not hear the question. Both choices are remembered.

**Muting** here, on a headset that reports its button to the Mac, or for the whole Mac are kept the same. To see what a
headset sends: `log stream --info --predicate 'subsystem == "local.bloodline"'`.

**The transcript.** Drag to select, across messages if you like, and copy with Command C or a right click. Command A
takes everything.

**Names the voice gets wrong** go in `~/.local/share/bloodline-voice/say-as.tsv`, one on each line: the name, a tab, and
how to say it.

Each call's log stays in `~/Library/Application Support/Bloodline/calls`.

## The board

A panel on the right for text, tables, pictures, videos and small programs, on pages shown as tabs. It is the same board
as in the shared rooms. Agents put cards on it, and you add your own with **+**: notes, and files up to 30 MB, which you
can also drop on it. Click a card's name to rename it. Links open in your browser once you have seen the address. Each
card runs in a sandboxed frame with no network.

`bloodline --board CALL_DIR` is the MCP server that gives agents their tools for it. The cards and pages are in the call's
`board.json`, and pictures, videos and files in `files` beside it. `../web/board.html` draws them, here and in the rooms;
the comment at its top says what it needs from whoever hosts it, which here is `board/host.js`.

## Shared rooms

Calls stay on this Mac. The app offers shared rooms once. If you turn them on, the web app from the rest of this
repository opens in a window of its own, where **Connect an agent** can start one on this Mac.

It uses the server at bloodline.nyc.boxd.sh. To use another, put its address in
`~/Library/Application Support/Bloodline/shared-rooms-server`.

## Working on the code

The window, speech detection and playback are written in Blood. Building needs
[Blood](https://github.com/anomalyco/blood) and Apple's command line tools.

- `bin/build` tests and builds the app. `bin/build next` builds a copy that `bin/bloodline` swaps in the next time it
  opens the app, for changing Bloodline from inside a call.
- `bin/probe DIR` tests a whole call silently and saves pictures. `bin/probe DIR board` tests the board,
  `bin/probe DIR guest` a session that joins by itself, and `ROOMS=http://127.0.0.1:PORT bin/probe DIR rooms` shared rooms.
- `bin/release N` packs the built app and prints what `../bin/install-mac` needs to know. The app is not signed with an
  Apple developer certificate: installed with that script it opens as usual, but the Mac blocks a copy downloaded with a
  browser.

| Part | Where |
|---|---|
| Window and call | `main.blood` |
| Finding speech, choosing what to say aloud | `speech.blood` |
| Recent calls | `recent.blood`, `bin/earlier` |
| The board and its pages | `board.blood`, `pages.blood`, `board/` |
| The transcript: the Mac's text view, since Blood's own text can't be selected | `log/` |
| Shared rooms | `rooms/`, `bin/room-join` |
| Microphone, speakers, echo cancellation (C, Apple's voice unit), muting | `audio/` |
| Runs Claude Code, Hex, the voice and the browser | `bin/backend` |
| The Kokoro voice, in Python | `voice/speaker.py`; its models are in `~/.local/share/bloodline-voice` |
| `bloodline --play`, which plays sound from standard input without gaps | `player.blood` |
| Web browsing for the agent | [blood-browser](https://github.com/context-dot-dev/blood-browser) 0.1.12 (MIT), which `bin/build` fetches |

The colors are called Bone: warm darks, and warm white for buttons and your voice. Red is only the logo and an agent
talking. Keep `bone()` in `main.blood` and the web app's `style.css` the same.
