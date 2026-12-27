# Voiceplates

**Nameplates, but for voices.**

<img src="Resources/icon/discord-icon.png" alt="" width="120" align="right">

Shows who is speaking in your Discord voice channel, on top of whatever you are
doing on the Mac: a game, the browser, anything.

Discord's own game overlay only exists on Windows. This is a small native
replacement for the one part you miss most: whose voice is that? It was made for
raids in World of Warcraft.

<img src="docs/overlay.png" alt="Three views of the overlay: only the people who are speaking, including yourself, everyone in the channel, and yourself muted." width="880">

## What it does

- **Nothing to start before you play.** It opens at login and shows up by itself:
  whenever you are in a voice channel, or only while certain apps are running.
  You choose in the settings.
- **Follows you** from voice channel to voice channel, and reconnects by itself
  when Discord restarts.
- **Works over full-screen games**, never takes the focus and lets every click
  through.
- **Stays where you put it.** Choose **Move Overlay** once and drag it into place.
- Shows only the people speaking, or everyone in the channel with muted people
  marked.
- **Shows when you can be heard yourself:** a green badge while Discord sends
  your voice, handy with push-to-talk. If you like, it stays and turns grey when
  you are silent and red when you are muted.
- English and German.

<img src="docs/settings.png" alt="The settings window: what you see, when it shows, start at login and the Discord connection." width="480">

The overlay is a separate window. It does not touch any game, its files or its memory.

## What you need

- macOS 14 or later
- The Discord desktop app (not Discord in the browser)

It is tested with World of Warcraft. Other games should work the
same way. If one covers the overlay, switch that game to windowed mode.

**Intel Macs:** the download contains an Intel version. It passes the automated
tests under Rosetta, but nobody has tried it on a real Intel Mac yet. If you do,
please open an issue and say how it went.

## Install

### Download

1. Get the ZIP from the [latest release](../../releases/latest), unpack it and
   move `Voiceplates.app` to your Applications folder.
2. Open it. macOS will refuse, because the app is not notarised by Apple (that
   takes a paid developer account).
3. Go to System Settings → Privacy & Security, scroll down and click
   **Open Anyway**.

If you would rather not trust a stranger's download, build it yourself:

### Build it yourself

Needs Apple's command line tools (`xcode-select --install`), not all of Xcode.

```sh
git clone https://github.com/HydraxSkarrag/Voiceplates.git
cd Voiceplates
./build.sh install
```

This puts the app into `~/Applications` and starts it.

## Connect it to Discord, once

Discord only lets approved partners offer this to everybody. Your own app may
always be used by you, so you create one. It is free and takes two minutes. The
window that opens on first start walks you through it:

<img src="docs/setup.png" alt="The setup window with its four steps." width="480">

1. In the [Discord Developer Portal](https://discord.com/developers/applications),
   create an app with **New Application**.
2. Under **OAuth2**, turn on **Public Client**, add the redirect
   `http://127.0.0.1` and save.
3. Copy the **Client ID** into Voiceplates. You never need the client secret.
4. Click **Connect**, then **Authorize** in Discord.

**For a guild:** one person can create the app and invite up to 50 people as
testers in the portal. Everyone then enters the same Client ID.

## If something is off

| What you see | What to do |
| - | - |
| No icon in the menu bar | Start Voiceplates from the Applications folder. |
| It doesn't start at login | Check **Start at Login** in the settings. The app has to be in an Applications folder. |
| "Waiting for Discord" | Start the Discord desktop app. Voiceplates tries again every five seconds. |
| "Discord needs you to log in again" | Choose **Reconnect to Discord** in the menu. |
| An OAuth2 error while connecting | Check the redirect. It has to be exactly `http://127.0.0.1`, without a slash at the end. |
| macOS asks for your keychain password | Happens after an update. Choose **Always Allow**. |
| No names over the game | In the settings, choose **Whenever I’m in a voice channel**. If that helps, the game was not in the list of apps. If names show up on the desktop but not over the game, switch it to windowed mode. |
| A warning sign in the menu bar | The connection needs you. The menu says why. |

## Privacy

Voiceplates talks to the Discord app on your Mac, to `discord.com` to log in and
renew the login, and to `cdn.discordapp.com` for profile pictures. Nothing else,
and nothing is recorded. It receives who is speaking, never the sound. The login
is stored in the macOS keychain.

## Development

```sh
swift build && python3 Tests/fake_discord.py   # tests against a stand-in for Discord
./build.sh release                             # ZIP for Apple silicon and Intel
Resources/icon/make.sh                         # renders the icon, needs Google Chrome
```

Texts are written in English in the source. Translations live in
`Resources/<language>.lproj`.

## Alternatives

[Overlayed](https://github.com/overlayeddev/overlayed) and
[Orbolay](https://github.com/SpikeHD/Orbolay) also run on Windows and Linux, and
Orbolay can do a good deal more.

## Licence

[MIT](LICENSE), except for the [icon](Resources/icon/LICENSE.txt), which is the
logo of [hydrax.org](https://www.hydrax.org).

An unofficial fan project, not affiliated with Discord or Blizzard
Entertainment. Discord and World of Warcraft are trademarks of their owners.
