# Roomies for Mac and Windows

The computer companion for **Roomies**, the app for the [Kode Dot](https://kode.diy) where your Claude chats live in a little house. Roomies works without it, but then it only knows how many chats are working. With it, every chat gets its own character.

<img src="images/house.png" width="230" alt="The house with several characters working"> <img src="images/card.png" width="230" alt="The card of one chat"> <img src="images/tokens.png" width="230" alt="What is left this week and the tokens of each model">

- **Always the same character** for each chat, with the chat's title.
- **What it holds is what the chat is doing**: a laptop when it edits files, a hammer when it runs commands, a telescope on the web, a book when it reads.
- **Its helpers** (subagents) are little balls loose in the room.
- **Touch a character** to see what it is on, how it ended or what it is asking you. In Spanish if you write to that chat in Spanish, in English otherwise.
- **Touch the tokens** to see what is left of your plan this week and which models used today's.

| | Download | State |
|---|---|---|
| **Mac** | [DMG](../../releases/tag/v1.0-beta.1) | Beta. The part that talks to the Kode is used every day on one Mac with Apple silicon. This packaged version with its menu has only passed its own tests, and nobody has tried it on an Intel Mac |
| **Windows** | [EXE](../../releases/tag/windows-v0.1-beta.1) | **Untested beta.** It passes its tests on Windows, but it has never been tried with a real Kode |

If something fails, or if it works, [tell us](../../issues).

You need the Claude desktop app, a Kode Dot with **Roomies** from the Kode marketplace ([app.kode.diy](https://app.kode.diy)), and your chats in Claude Code (in the Claude app or in a terminal).

## Pair your Kode with Claude

You do this once. Open Roomies on your Kode: it shows you the same steps.

| 1 | 2 | 3 | 4 |
|---|---|---|---|
| <img src="images/step-1.png" width="190" alt="Help, Troubleshooting, Enable Developer Mode"> | <img src="images/step-2.png" width="190" alt="Developer, Open Hardware Buddy"> | <img src="images/step-3.png" width="190" alt="Connect, then pick your Kode"> | <img src="images/step-4.png" width="190" alt="A six-digit code"> |
| **Turn on developer mode** | **Open Hardware Buddy** | **Connect** | **Type the code** |

1. **Turn on developer mode in Claude.** Sign in to the Claude app first.
   - **Mac:** in the bar at the very top of the screen, **Help > Troubleshooting > Enable Developer Mode**.
   - **Windows:** click the **☰** menu at the top left of the Claude window, then **Help > Troubleshooting > Enable Developer Mode**.
   - The Help in your profile menu is a different one. If Claude asks to restart, let it.
2. In the same place there is now a **Developer** menu. Choose **Open Hardware Buddy**.
3. Click **Connect** and pick **Claude Kode** followed by four characters.
4. Your Kode shows six digits. Type them on your computer when it asks.

If something doesn't show up:

- **No Developer menu, or no Hardware Buddy in it:** update the Claude app, close it completely and open it again. On a work computer, your company may have turned developer mode off.
- **Your Kode isn't in the list:** check that Bluetooth is on and that Roomies is open on the Kode.
- **It was paired and no longer connects:** remove **Claude Kode** in your computer's Bluetooth settings and pair it again.

Hardware Buddy is a feature for makers that Anthropic doesn't officially support, so the menus may change.

## Set it up on a Mac

You need macOS 14 or later.

1. Download the [DMG](../../releases/tag/v1.0-beta.1) and drag **Roomies for Mac** onto Applications.
2. Open it. It isn't notarized by Apple, so your Mac will stop it the first time: go to **System Settings > Privacy & Security** and click **Open Anyway**. If you'd rather not, build it yourself.
3. Say yes to Bluetooth. A little house appears in the menu bar. Click it to see how the connection is going or to turn on **Open at Login**.

## Set it up on Windows

You need a 64-bit PC with Windows 11 and Bluetooth (Windows 10 version 2004 or later may work).

1. Download [`Roomies-for-Windows.exe`](../../releases/tag/windows-v0.1-beta.1) and put it somewhere it can stay. There is nothing to install.
2. Open it. It isn't signed, so Windows may say it protected your PC: click **More info**, then **Run anyway**. If you'd rather not, build it yourself.
3. Look for its icon next to the clock. It may be behind the arrow. Click it to see how the connection is going or to turn on **Open at sign-in**.

Keep the Claude app open: this program uses the connection it already has with your Kode. The first thing to check on Windows is that both can share it.

## What it reads and where it goes

- It **reads** the records Claude Code keeps on your Mac (`.claude/projects` in your user folder) and the Claude app's list of chats. It never changes them.
- It **sends your Kode**, over the paired Bluetooth connection: each chat's title, one line about what it is doing, and today's token counts. Those words show on its screen, so mind who can see it.
- Every ten minutes it runs `claude -p /usage`, Claude Code's own command, to ask how much of your plan is left.
- It has no server, no account and no analytics. It keeps one file of its own: which character belongs to which chat.

The records of Claude Code are not a public format. A future version could change them, and this app would need an update.

## Build it

**Mac:** you need Apple's command line tools (`xcode-select --install`).

- `./build.sh` makes the app and the DMG in `build/`, and runs the tests.
- `"build/Roomies for Mac.app/Contents/MacOS/Roomies for Mac" --mira` prints once what it would tell the Kode, with no Bluetooth.

**Windows:** you need the [.NET 10 SDK](https://dotnet.microsoft.com/download).

- `dotnet publish windows -c Release -o out` makes `out\Roomies for Windows.exe`.
- `--test tests.txt` runs the tests, and `--look look.txt` writes once what it would tell the Kode, with no Bluetooth.

The Mac app is in `Sources/`, the Windows one in `windows/`. Comments in the Mac code are in Spanish.

## License

[GPL-3.0-or-later](LICENSE). An independent project, not made or endorsed by Anthropic. Claude is a trademark of Anthropic.
