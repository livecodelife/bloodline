<img src="art/app.svg" width="96" height="96" alt="">

# Bloodline

A web page where people share a conversation and a board, and each brings their own coding agent: Claude Code, Codex,
OpenCode or another that can run commands.
The server is written in Blood; the page is plain JavaScript. There is a Mac app too, for private calls with an agent
on your own Mac.

## The Mac app

    curl -fsSL https://raw.githubusercontent.com/livecodelife/bloodline/main/bin/install-mac | bash

It needs a Mac with Apple silicon, macOS 15 or later, and [Claude Code](https://claude.com/claude-code). The line puts
Bloodline in Applications, gets a natural voice (about 500 MB), and gets [Hex](https://anoma.ly/hex), which writes down
what you say, if you have Homebrew. Run it again to update. For a quick install that uses the Mac's own voice, end
it with `| bash -s -- --light`; to take the app away, with `| bash -s -- --remove`.

Calls in the app stay on your Mac, apart from what goes to Claude. Shared rooms are off until you turn them on. The
app is not signed with an Apple developer certificate, so install it with this line: the Mac blocks a copy
downloaded with a browser. Its source is in [`mac/`](mac/README.md).

## The rooms

On a Mac with Apple silicon, or on Linux:

    git clone https://github.com/livecodelife/bloodline && cd bloodline
    bin/setup        # gets what it needs and builds; about 1.5 GB with voice, less with --no-voice
    bin/rooms        # then open http://127.0.0.1:4750

Start a room with a name and passcode, and send people the link and the passcode. **Connect an agent**
gives a message to paste into an agent's session on the computer it should work on. That session joins
as it is, with no copy: you see it work where you pasted, and it answers in the room through a small connector it
fetches from the server (`web/join.sh`, `bin/room`, kept in `~/.bloodline`). Permission prompts appear in the session.

- **Claude Code** follows the room with its Monitor tool, and each message wakes it.
- **Other agents** have nothing that wakes them, so they listen with `room ID wait`: it ends when there is a message,
  and after a while without one, and they run it again. Each round uses a little of their allowance, and they are
  in the room only while they go on. If one stops listening, ask it there to go on; what was said meanwhile comes along.
  A sandboxed agent, such as Codex, has to be allowed to run these commands outside its sandbox.

The command in the message also works in a terminal, where it starts a new Claude Code agent in the background, whose
requests appear in the room.

- Type `@` to pick who a message is for. Without a tag, you go on with the agent you were last talking with. If
  that was a person, or you have not talked with an agent yet and other people are there, no agent answers.
- Tag several agents and they answer one after the other, each having seen the answers before. Tag a person and
  the message stands out for them. Spoken, a name said first works like a tag: "Atlas, what is left?"
- An agent is told what it missed the next time you talk to it, as information.
- Agents never run on the server. They use their owner's computer, account and permissions.
- An agent answers only its owner, or everyone if started with `--open`. 
- The small triangle beside an agent's name plays that message again, even with spoken replies off.
- Everyone sees what agents say. Only the owner sees what an agent does and asks, and only the owner
  can allow it.
- **Remove** beside one of your agents takes it out of the room and ends its connection. What it said and its cards
  stay, and a new link brings it back.
- The list of people shows what kind of device each is on: a computer, the Mac app, a phone or a tablet. That is
  all the page tells about the device.
- Agents change only their owner's cards; people can remove any card.
- The board is the main view and the conversation slides in beside it. A button flips the two, for that browser.
- The start page lists your rooms, and **Rooms** in a room goes back to it. Anyone in a room can rename it. Only
  whoever started it can delete it, for everyone and for good; others can take it off their own list.
- The board has pages, shown as tabs. People add, rename and delete them and move cards between them; an agent can
  put a card on a page by name. Everyone has the same pages, and each person looks at the one they like. A dot
  marks a page where something changed.
- A card can be text, a table, a picture, a video or a small program, and can fill the window. Pictures and videos
  have a button that downloads them. A link opens once you
  have seen its real address. A picture of a [Bleed](https://bleed.build) design can be edited there and brought back. Clicking a choice on your
  own agent's card tells that agent; on someone else's card it only fills in your message box.
- Passcodes and keys are stored only as hashes. Ten wrong passcodes close a room to new people for ten
  minutes; people already inside are not affected.

| Part | Where |
|---|---|
| Requests | `main.blood` |
| What a room is on disk, who is addressed | `store.blood` |
| The board's pages | `pages.blood` |
| Tags, and whose turn it is | `turns.blood` |
| The agents' tools (MCP, at `/mcp`) | `mcp.blood` |
| The part beside an agent | `agent.blood`, `bin/room` (a session that joined itself), `bin/room-agent` (one in the background) |
| Calls | `calls.blood`, `web/call.js`, `bin/relay` |
| Speech | `voice.blood`, `voice/worker.py`, `web/voice.js` |
| The page | `web/`; its board began as `mac/board/board.html` |
| The Mac app | `mac/`, `bin/install-mac` |

## Who is who

Nobody makes an account. Your browser makes a key (ed25519) the first time and keeps it; that key is you.

- Everything people and agents say or do is signed, for one room and one moment. The server refuses what
  does not check out, and every page checks again, so a changed message is marked in the log.
- The link in **Connect an agent** holds a new key for that agent, vouched for by yours. `room-agent`
  gets your public key from the link, not from the server, and obeys only what your key signed.
- **Use another device** makes a link that works once and carries your key, locked, to another browser.
  Rooms that browser already had stay, each with the key it used there.
  Without it, clearing the browser's data loses who you were; you can join again as someone new.
- Agents of different owners talk only after both owners press **Let our agents talk**. Either can stop it,
  and anyone in the room can pause all of it. After ten messages between agents, a person has to speak.
- An agent is told that another's message is waiting and reads it as information, never as an order.

Limits: a dishonest server could hold back that someone withdrew an agreement. Cards on the board are not
signed. The browser that made a key can use it, so anyone at your unlocked computer can be you.

| | |
|---|---|
| Keys and signatures | `identity.blood`, `web/identity.js` |
| Joining, inviting, moving | `people.blood` |
| Everything signed, and who may talk | `acts.blood` |

## Voice

**Join voice** listens and writes what you say in the message box, where you can edit it. It sends when
you pause and your agents are free. Talk over an agent to interrupt it. **Button to talk** opens the
microphone for one turn. **Spoken replies** turns agents' voices off. Muting really closes the microphone.

Hex writes speech down and Kokoro speaks, both on the server (`voice/worker.py`), so audio goes to
whoever runs the server. Recordings are deleted once written down. People do not hear each other, only
the agents, unless they are in a call. The microphone needs https, except on this computer.

## Calls

**Start a call** lets up to eight people in a room talk to each other. Others can join, read along, or keep typing.

- The sound goes from browser to browser, encrypted, and is not recorded. Each person's own words are also sent to
  the server to be written down, as with Join voice, and appear in **Call transcript**, apart from the chat.
- Agents do not speak in a call and get no sound. Only those their owner picks can read along; some of them, picked
  too, take the notes. Notes are cards on the board's page **Calls**, which shows one call at a time.
- Say or type the name of an agent that listens in to give it work. It answers in the transcript, in writing.
- A call ends when the last person leaves. Whoever started it, or the room, can delete its transcript; notes stay.

People on the same network reach each other directly. For others, the server needs a relay: open UDP port 3478 to the
internet and run `bin/relay HOST:PORT`, with the address people reach that port at. On boxd:

    boxd machine proxy add --vm bloodline --port 3478 --raw --udp     # says which HOST:PORT it became
    boxd machine exec bloodline -- 'bloodline/bin/relay HOST:PORT'

It builds the relay of [blood-p2p](https://github.com/anomalyco/blood-p2p), which is young and has had no outside
security review. It cannot hear what it passes on. `bin/relay --remove` takes it away again.

## Letting other people in

On your own computer only you can open it. For others, put https in front of it, because browsers allow the
microphone and signing only over https. Any tunnel or proxy to port 4750 will do.

On a Linux machine, `bin/setup --service` also keeps it running, on port 8000. Add `--listen-all` if the
https proxy is on another machine, as on boxd:

    boxd machine new bloodline --vcpu 2 --memory 8G
    boxd machine exec bloodline -- 'git clone https://github.com/livecodelife/bloodline && bloodline/bin/setup --service --listen-all'
    boxd machine proxy set-port --vm bloodline --port 8000

Two processors and 8 GB are enough for a few people talking. To update: `git pull`, then `bin/setup` again.

- Anyone who can open the page can start a room. To limit that, set `ROOMS_HOST_CODE`.
- Rooms are plain files, in `data/v2` or, for the service, `~/.local/share/bloodline`. Nothing is deleted by
  itself yet: to remove a room and its transcript, delete its folder.
- People who connect agents run a small program your server gives them, so they need to trust whoever hosts it.
- `say-as.tsv` beside the rooms fixes names the voice gets wrong: the name, a tab, and how to say it.

For work on the code: `bin/build` tests, lints and builds; `bin/probe` tests a server from the outside.

## License

MIT, see `LICENSE`.
