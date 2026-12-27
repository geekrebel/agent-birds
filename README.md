# Agent Birds

Floating desktop pets, one per Claude Code or Gemini desktop app agent session, with a speech bubble and a green or orange marker when an agent needs you or has finished.

## How it works

- Claude Code hooks (in `~/.claude/settings.json`) call `~/.agent-birds/bin/agentbirds hook` on each session event.
- The Gemini desktop app's agent (Antigravity) gets a local plugin at `~/.gemini/config/plugins/agent-birds` whose `hooks.json` calls `agentbirds hook-gemini`. Gemini pets have a ✦ in their label.
- The same plugin also covers the Antigravity app, which reads the same `~/.gemini/config` folder.
- Ordinary Gemini desktop app chats don't run hooks. The overlay reads the app's local chat cache read-only (`~/Library/Caches/com.google.GeminiMacOS/Gemini/user1/ChatInfo2.store`) and shows a ✦ "Done" pet when Gemini replies. If the Gemini app is already in front, the pet is marked seen automatically.
- The hook writes one small JSON file per session to `~/.agent-birds/sessions/`.
- The overlay app reads that folder every second and draws the pets in a column at the right edge of your main screen (the one with the menu bar), the lowest one 10% of the screen height up from the bottom, until you drag them elsewhere. They stay on that screen whichever one you work on. Bubbles open to the left of their pet, or to the right when the pets stand near the left edge.

| Pet | Meaning |
| --- | --- |
| Thinking dots, pecking | working |
| Orange `!`, flapping, bubble (always shown) | needs you (question, plan approval, permission prompt) |
| Green check, green name tag, faint green glow | finished its turn; hover to see the summary bubble |
| Still, faded, "z" | you've already looked |

The birds hop, bob and flap in their spot; turn off Hop and bob in Settings to have them stand still. After 10 minutes of waiting, a pet that needs you gets a faint red glow.

The label is a short phrase taken from the session title (picked on your Mac, no network). Right-click › Rename… sets your own; names are saved in `~/.agent-birds/names.json`. Scheduled runs (Claude Code sessions started by a scheduled task, and scheduled Claude chats) get a pet too, unless you turn off Include scheduled runs in Settings. All runs of one Claude Code scheduled task share a single pet, which shows the latest run (or one that is waiting for your answer).

## Settings and decks

🐦 › Settings… (or `agentbirds settings`) has the deck, size, movement, character names, Santa hats, volume, scheduled runs, and how long quiet pets stay.

A deck is a set of characters. **Birds** (the default) and **Critters** are built in. To add your own, put a folder of pictures in `~/.agent-birds/decks`; the folder name is the deck's name and each picture is a character:

```
~/.agent-birds/decks/My Deck/Rocky.png     the character
~/.agent-birds/decks/My Deck/Rocky-2.png   optional second frame
~/.agent-birds/decks/My Deck/Rocky.wav     optional call (.mp3, .m4a and .aiff work too); without one it's a soft pop
```

Square pictures with a transparent background look best. Each deck remembers who it gave to which session. Decks stay on your Mac; they aren't part of this repo.

## The birds

Every pet is an Australian bird, drawn with the pixel sprites from the G'day Bird app (two frames each, Santa hats through December unless you turn them off). The twelve core birds are handed out first: Kookaburra, Magpie, Cockatoo, Galah, Lorikeet, Lyrebird, Willie (wagtail), Fairy-wren, Frogmouth, Ibis, Swan and Rosella. With more than twelve pets the spares join: Miner, Plover (masked lapwing), Pigeon, Butcherbird, Kingfisher and Eastie (eastern rosella). Two pets on screen never share a bird while a free one is left, and each session keeps its bird (saved in `~/.agent-birds/birds.json`).

To refresh the sprites after changing them in G'day Bird, run `python3 tools/import_birds.py` (it reads `~/code/gdaybird`) and rebuild.

## The critters

18 round characters drawn for this app in `Sources/AgentBirds/Critters.swift`: Bear, Bunny, Cat, Fox, Chick, Koala, Hedgehog, Pig, Turtle, Bee, Ghost, Cactus, Mushroom, Strawberry, Robot, Cloud, Avocado and Mouse. Their faces show the state: open eyes while working, wide sparkling eyes and a big smile when done, closed eyes while waiting on you (with the orange `!`). Each one uses the call of one of the birds.

## Sounds

Each bird has its own synthesised call (no audio files): the kookaburra laughs, the magpie warbles, the cockatoo screeches, the frogmouth oom-oom-ooms, the lyrebird does impressions, and so on. Hear them all with `~/.agent-birds/bin/agentbirds calls`, or one with `agentbirds calls galah`.

Calls are deliberately soft: high notes are pulled down, harsh overtones are filtered out, each call fades out within 1.2 seconds, and they play at low volume. The 🐦 menu › Sound sets the level: Off, Whisper, Soft (default) or Normal. Picking a level plays a short magpie sample.

- Always silent while any microphone is in use (a Zoom, Meet, Teams or FaceTime call, dictation, a recording). Checking this needs no permission and doesn't listen to anything.
- A pet calls once when it starts needing you (quieter when it has only finished).
- One reminder for all waiting pets: the call of the longest-waiting one, every 3 minutes, from 10 until 30 minutes of waiting. After that only the bubble and red glow remain.
- Also silent while the pets are hidden from the 🐦 menu, during full-screen video, and for snoozed pets. A call that came in while silent plays once sound is back.
- The reminder clock is saved (`~/.agent-birds/nag.json`), so restarting Agent Birds doesn't set off a burst of calls.

A bubble shows the session's title and the agent's latest reply or question. **Hover** a pet to read the first paragraphs, with buttons: Open, Seen, snooze 15m or 1h (Wake when snoozed). The ✕ at the pet's top right sends it away until something new happens.

**Click** a pet to bring its app to the front and mark it seen. **Right-click** for: rename, mark seen, snooze, dismiss. **Drag** a pet to move them all, onto another screen too; if that screen is unplugged they wait on the main one and go back when it returns (🐦 › Move pets back to the corner undoes it). Drag the handle at the top left of a hovered pet (top right near the left edge) to resize them all, from half size to 1.4×; bubbles keep their size. **Swipe right** with two fingers to tuck them into a tab at the screen edge; click the tab or swipe left to bring them back. The tab is green when something finished and orange when something needs you. The 🐦 menu-bar icon shows how many need you, and has Settings, Hide and Quit.

## Commands

```bash
swift build -c release                      # build
.build/release/AgentBirds install-hooks      # copy binary + add hooks (backs up settings.json)
~/.agent-birds/bin/agentbirds &               # run the overlay
~/.agent-birds/bin/agentbirds demo            # fake pets for a preview; clear-demo removes them
~/.agent-birds/bin/agentbirds uninstall-hooks # remove the hooks
```

## Positions and clean-up

Each pet keeps the spot where it first appeared; new pets join at the top, so the others never move. The order is saved in `~/.agent-birds/order.json`. When pets disappear:

- **Results you haven't seen stay.** A pet that needs you, or has finished and you haven't looked yet, stays for up to 24 hours, even if its session has ended. Once you've seen it, it follows the rules below.
- **Everything else goes after 8 hours with no agent activity** (3 or 24 if you pick that in Settings) (a message, a reply, a tool run). Looking at a session doesn't count as activity.
- **Ended sessions** lose their pet as soon as it has nothing unseen to show.
- The ✕ (or right-click › Dismiss pet) removes one any time. If more pets exist than fit on screen, the stalest ones that don't need you are left out.

## The session you're looking at

When a Claude desktop app session is open on screen, its pet gets a soft blue halo and a blue label, so you can see which pet belongs to what you're reading. After about a second on screen the pet counts as seen: its bubble and calls stop. A quick click through to another session doesn't count. The halo stays for as long as that session is on screen (split view shows several). Two sessions with the same title can't be told apart this way: both get the halo, neither is marked seen automatically.

This reads the open session's title through the macOS Accessibility API, so it needs the Accessibility permission. It never asks on its own: choose 🐦 › Allow Accessibility… (System Settings › Privacy & Security › Accessibility). The installer signs the binary with your Apple Development certificate when you have one, so the permission survives rebuilds. Without one it signs ad hoc with a rule that names only the identifier `com.agentbirds.overlay`, so the permission still survives rebuilds; the trade-off is that any program that replaces the binary under that identifier keeps the permission too. Gemini app chats are already marked seen while the Gemini app is in front; Antigravity and terminal sessions don't get the halo.

## Snooze

Right-click a pet › Snooze › 15 minutes, 1 hour or 3 hours. A snoozed pet sleeps in its spot with 💤 on its label: no bubble, no sounds, and it isn't counted in the menu bar. Hover it to see what it's waiting on and how long is left. It stays quiet even if the agent finishes or asks something new; when the time is up it calls if it still wants you. Right-click › Wake up ends it early. The 🐦 menu has Snooze all pets (also covers pets that appear during the snooze) and Wake all. Snoozes are saved in `~/.agent-birds/snooze.json`, and the idle clock restarts when a snooze ends.

## Full-screen video

While a video app (Apple TV, QuickTime, VLC, IINA, Infuse, Plex, Stremio, Netflix…) or a browser is frontmost and full screen (including on notched MacBook screens, where full screen stops below the notch), the pets hide and stay silent. The 🐦 count in the menu bar still updates. The app list is in `Sources/AgentBirds/VideoGuard.swift`.

## Known limits (prototype)

- Clicking a Claude desktop app session opens that exact session (via `claude://code/continue?session=local_…`). Terminal sessions only bring the terminal app forward, not the specific tab.
- Gemini has no "waiting for permission" hook event, so a Gemini pet can't tell you it's blocked on an approval; it shows working until the turn ends. Errors and limits show as needs-you.
- Clicking a Gemini app chat pet opens that chat (via `googlegemini://conversation/c_…`). Clicking an Antigravity pet opens that app, not the specific conversation. Agent pets are labelled with your first prompt.
- Normal Claude app chats (Chat mode, including Projects) run on Anthropic's servers and run no hooks. Agent Birds reads their status from the app's sidebar through Accessibility ("Running", "Unread response", "Awaiting input", "Something went wrong"), so it only learns about them while the app is in Chat mode. In Code mode a running chat's pet turns to "probably replied" when the Claude mode button shows a hint. A pet goes once the chat's status clears (you've read it). Clicking one switches to Chat mode and opens the chat.
- Gemini app chat text and titles are encrypted in its cache, so those pets only say "Gemini chat · <time>" and "Gemini replied", not what was said.

## Start at login

`~/Library/LaunchAgents/com.agentbirds.overlay.plist` starts the overlay at login and restarts it if it crashes. Quitting from the 🐦 menu stops it for the rest of the session. To turn it off completely:

```bash
launchctl bootout gui/$(id -u)/com.agentbirds.overlay && rm ~/Library/LaunchAgents/com.agentbirds.overlay.plist
```

After rebuilding, run `install-hooks` again to copy the new binary, then restart the overlay:

```bash
launchctl kickstart -k gui/$(id -u)/com.agentbirds.overlay
```

## License

MIT, see [LICENSE](LICENSE). This covers the bird sprites from G'day Bird too.
