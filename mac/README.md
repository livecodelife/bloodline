# Bloodline for the Mac

A Mac app for talking to a Claude Code agent. The window, speech detection and playback are written in
Blood. Hex turns speech into text and Kokoro speaks, both on this Mac; the text goes to Claude.

Install it with the line in the [main README](../README.md). It needs a Mac with Apple silicon, macOS 15, Claude Code,
and [Hex](https://anoma.ly/hex) to hear you. Without the Kokoro voice it uses the Mac's own.

    bloodline                 # a new agent in this folder joins the call
    bloodline ~/some/folder   # a new agent there
    bloodline --resume ID     # a copy of an earlier Claude Code session

Run by a Claude Code session, `bloodline` brings a copy of that session onto the call. One agent is on
the line at a time; a new one takes over. The agent runs in your default permission mode, or auto if
you have not set one, so you are only asked when something is blocked.

Join, then talk. Pause to send, talk over the agent to interrupt it, Leave to hang up. Actions that
need permission wait for Allow or Deny. You can always say "deny". Saying "allow" only works for the
harmless actions listed in `low_risk` in `speech.blood`; everything else needs a click.

| Part | Where |
|---|---|
| Window and call | `main.blood` |
| Finding speech, choosing what to say aloud (tested) | `speech.blood` |
| Unbroken playback, also used to read terminal replies aloud | `player.blood` |
| Microphone, speakers, echo cancellation (C, Apple's voice unit) | `audio/` |
| Runs Claude Code, Hex, the voice and the browser | `bin/backend` |
| Kokoro voice, Python | `voice/speaker.py`; its models are in `~/.local/share/bloodline-voice` |
| Web browsing for the agent | `tools/blood-browser` 0.1.12 (MIT, context-dot-dev) |

Opening the app shows your recent calls; click one to pick it up again. Delete puts a call in the Trash, but not
Claude Code's own copy of the session.

Muting here, on a headset that reports its button to the Mac, or for the whole Mac are kept the same.
To see what a headset sends: `log stream --info --predicate 'subsystem == "local.bloodline"'`.

**Button to talk** keeps the microphone closed until you press the headset's play button (or Talk),
plays a tone when it is on, and closes it once your turn is sent. Bluetooth headsets only send that
button while their microphone is closed, so it can start a turn but not end one.

**Spoken replies** turns the voice off: replies are only shown, and allowing an action takes a click,
since you did not hear the question. Both choices are remembered.

`bin/build` tests and builds the app. `bin/build next` builds a copy that `bin/bloodline` swaps in the
next time it opens the app, for changing Bloodline from inside a call. Building needs Blood and Apple's command line tools. `bin/probe DIR` tests a whole call silently and saves pictures.
Each call's log is kept in `~/Library/Application Support/Bloodline/calls`.

`bin/release N` packs the built app and prints what `../bin/install-mac` needs to know. The app is not signed with an Apple
developer certificate: installed with that script it opens as usual, but a copy downloaded with a browser is blocked by the Mac.

Names the voice gets wrong go in `~/.local/share/bloodline-voice/say-as.tsv`, one `written<tab>spoken` per line.

## The transcript

Drag to select, across messages if you like, and copy with Command C or a right click. Double click takes a
word, triple click a paragraph, Shift click extends, Command A takes everything. It stays selected while a
reply is still being written. Typing goes back to the message box. Blood's own text can't be selected, so
this part is the Mac's text view (`log/log_mac.m`).

## Shared rooms

Calls stay on this Mac. A strip offers shared rooms once; if you turn them on, the web app (the rest of this repository)
opens in a window of its own (`rooms/rooms_mac.m`), where "Connect an agent" can start one on this Mac
(`bin/room-join`). `shared-rooms-server`, beside the other settings, names another server.
`ROOMS=http://127.0.0.1:PORT bin/probe DIR rooms` tests it.

## Colors

The theme is called Bone: warm darks, and warm white for buttons and your voice. Red is only the logo and an
agent talking. Keep `bone()` in `main.blood` and the web app's `style.css` the same.

## The board

A panel on the right that agents fill with Markdown, HTML, JavaScript or picture cards. `bloodline --board
CALL_DIR` is the MCP server (put_card, remove_card, clear_board, read_board); cards live in the call's
`board.json`, and so do its pages, shown as tabs (`pages.blood`; agents use a card's `page`, and edit_pages). `board/board.html` draws them and knows nothing about the Mac, so a web app can host the
same page: call `board.set({cards, pages})` and handle `board.onremove(id)`,
`board.onwide(on)` and `board.onsend(id, title, text)` (a click on something with `data-send` tells the agent). Each card runs in a sandboxed
frame with no network. `bin/probe DIR board` tests it.
