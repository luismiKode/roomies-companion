# Roomies for Mac

The Mac companion for **Roomies**, the app for the [Kode Dot](https://kode.diy) where your Claude chats live in a little house. Roomies works without it, but then it only knows how many chats are working. With it, every chat gets its own character.

<img src="images/house.png" width="230" alt="The house with several characters working"> <img src="images/card.png" width="230" alt="The card of one chat"> <img src="images/tokens.png" width="230" alt="What is left this week and the tokens of each model">

- **Always the same character** for each chat, with the chat's title.
- **What it holds is what the chat is doing**: a laptop when it edits files, a hammer when it runs commands, a telescope on the web, a book when it reads.
- **Its helpers** (subagents) are little balls loose in the room.
- **Touch a character** to see what it is on, how it ended or what it is asking you. In Spanish if you write to that chat in Spanish, in English otherwise.
- **Touch the tokens** to see what is left of your plan this week and which models used today's.

**Beta.** The part that talks to the Kode is used every day on one Mac with Apple silicon. This packaged version with its menu has only passed its own tests, and nobody has tried it on an Intel Mac. If something fails, or if it works, [tell us](../../issues).

## Set it up

You need macOS 14 or later, the Claude desktop app, a Kode Dot with **Roomies** from the Kode marketplace ([app.kode.diy](https://app.kode.diy)), and your chats in Claude Code (in the Claude app or in a terminal).

1. Open Roomies on your Kode and follow its three steps to pair it with the Claude app.
2. Download the DMG from [Releases](../../releases) and drag **Roomies for Mac** onto Applications.
3. Open it. It isn't notarized by Apple, so your Mac will stop it the first time: go to **System Settings > Privacy & Security** and click **Open Anyway**. If you'd rather not, build it yourself.
4. Say yes to Bluetooth. A little house appears in the menu bar. Click it to see how the connection is going or to turn on **Open at Login**.

Keep the Claude app open: this app uses the connection it already has with your Kode.

## What it reads and where it goes

- It **reads** the records Claude Code keeps on your Mac (`~/.claude/projects`) and the Claude app's list of chats. It never changes them.
- It **sends your Kode**, over the paired Bluetooth connection: each chat's title, one line about what it is doing, and today's token counts. Those words show on its screen, so mind who can see it.
- Every ten minutes it runs `claude -p /usage`, Claude Code's own command, to ask how much of your plan is left.
- It has no server, no account and no analytics. It keeps one file of its own: which character belongs to which chat.

The records of Claude Code are not a public format. A future version could change them, and this app would need an update.

## Build it

You need Apple's command line tools (`xcode-select --install`).

- `./build.sh` makes the app and the DMG in `build/`, and runs the tests.
- `"build/Roomies for Mac.app/Contents/MacOS/Roomies for Mac" --mira` prints once what it would tell the Kode, with no Bluetooth.

Comments in the code are in Spanish.

## License

[GPL-3.0-or-later](LICENSE). An independent project, not made or endorsed by Anthropic. Claude is a trademark of Anthropic.
