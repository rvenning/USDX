# UltraStar Deluxe: Encore

[![Latest release](https://img.shields.io/github/v/release/rvenning/USDX?label=download)](https://github.com/rvenning/USDX/releases/latest)
[![License](https://img.shields.io/badge/license-GPL--2.0--or--later-blue.svg)](LICENSE)

Encore is a modernised fork of the free karaoke game [UltraStar Deluxe](https://github.com/UltraStar-Deluxe/USDX), with a new look made for the TV. Your song files, the scoring, the party modes, the editor and the original themes are all still there.

This is an unofficial fork. It is not made or supported by the UltraStar Deluxe team, but all credit for the game itself belongs to them. The official project is at [usdx.eu](https://usdx.eu/).

**[Download the latest version](https://github.com/rvenning/USDX/releases/latest)** for Windows and for Macs with Apple Silicon.

![Song selection as a grid of covers](docs/screenshots/song-selection.jpg)

| Singing | Main menu | Player setup |
|---|---|---|
| ![Two players singing](docs/screenshots/singing.jpg) | ![Main menu](docs/screenshots/main-menu.jpg) | ![Player setup](docs/screenshots/player-setup.jpg) |

The songs and covers in the pictures are made up. No songs are included with the game.

## What is new
- **Cover grid:** the song selection is a smoothly scrolling grid of covers with a preview beside it
- **Headliner:** a career for one singer, press H in the main menu. Choose your set for each crowd, sing your way through 12 gigs with your own songs, and risk an encore. You are measured against your own usual level
- **Song queue:** press U in the song selection to queue songs with their singers. "Up next" shows who takes which microphone. Guests can add songs with their phones by scanning a QR code, also while somebody sings
- **Leaderboard:** press B in the song selection to see who leads tonight, who beats their own usual score and who is best of all time. Every singer has a page with best songs, progress and strongest genre. Guests see the leaderboard on their phones too
- **Top 5 and personal bests:** every song shows its five best singers, and after a song everybody sees what they achieved
- **Finale:** finish the evening with a podium that reveals the places one by one, and awards for everybody
- **Sorting and filters:** press L in the song selection to sort by artist, title, year, genre or difficulty, and to filter by genre, decade, difficulty and artist. Every song shows its difficulty as 1 to 5 stars, calculated from its notes
- **Quick change of singers:** press N in the song selection to choose who sings on which microphone. Singers are remembered with their picture and difficulty
- **Moving pitch dot:** a dot follows your voice continuously while you sing. It is only a display, the scoring is unchanged
- **New theme:** menus, singing, results, party mode and jukebox in one style, readable from the couch

You can have the old look back at any time:

| To get | Choose |
|---|---|
| The original themes | "Modern" or another theme in Options > Themes |
| The other song menus | "Song Menu" in Options > Game |
| The classic singing bars | "Classic" as "Pitch display" in Options > Advanced |

## Installation

| System | File in the [latest release](https://github.com/rvenning/USDX/releases/latest) |
|---|---|
| Windows (64 bit) | `windows-installer.exe`, or `windows-portable.zip`: unpack it into a folder of its own and start `ultrastardx.exe` |
| macOS 11 or later, Apple Silicon | `macos-apple-silicon.dmg`: copy the app into Applications |

- The files are not signed with a developer certificate, so Windows and macOS may warn before the first start. On a Mac, allow it in System Settings > Privacy & Security > Open Anyway.
- Encore uses the same program name and settings folder as UltraStar Deluxe. If you have that installed, use the portable version to try Encore on Windows. On a Mac the app replaces it.
- There is no Linux or Intel Mac build of Encore. For those systems, get the original from [its releases](https://github.com/UltraStar-Deluxe/USDX/releases/latest), [flathub](https://flathub.org/apps/eu.usdx.UltraStarDeluxe) or the Arch Linux [AUR](https://aur.archlinux.org/packages/ultrastardx-git).

The release notes say what has been tested and what has not. Please report problems with Encore [here](https://github.com/rvenning/USDX/issues), not to the UltraStar Deluxe team.

## Configuration
- To set additional song directories change your config.ini like this:
```ini
  [Directories]
  SongDir1=C:\Users\My\Music\MyUSDXSongs
  SongDir2=F:\EvenMoreUSDXSongs
  SongDir...=... (some more directories)
```
- To enable joypad support change config.ini `Joypad=Off` to `Joypad=On`
- To enable 2 or 3 player each on 2 screens, disable the full screen mode, extend your desktop horizontally and set the resolution to fill one screen. Then, in the config.ini set `Screens=2` and restart the game.
- The primary folder for songs on macOS is `$HOME/Music/UltraStar Deluxe`, which is created when UltraStar Deluxe is run for the first time.
- On macOS, by default the `config.ini` file is created in `$HOME/Library/Application Support/UltraStar Deluxe` when UltraStar Deluxe is run for the first time.
- When running in borderless fullscreen mode, the monitor it runs on can be configured by setting `Graphics.PositionX/Y` to an offset in pixels.

## Further documentation
The [documentation](https://usdx.eu/docs/) contains more information on:
* [Command-line parameters](https://usdx.eu/docs/command-line-parameters/)
* [Controls](https://usdx.eu/docs/controls/)
* [Customization](https://usdx.eu/docs/customization/)

## Compiling
The source of Encore is in the branch [`encore`](https://github.com/rvenning/USDX/tree/encore). The branch `master` follows the original project.

The game has an Autotools-based buildsystem and can be compiled by running `./autogen.sh && ./configure [--enable-debug] && make`. The executable will be `game/ultrastardx[.exe]`. For dependencies, OS-specific notes and configure flags, see [COMPILING.md](COMPILING.md).

These scripts build the release files:

| Script | Result |
|---|---|
| [`tools/dev/build-win-like-github.sh`](https://github.com/rvenning/USDX/blob/encore/tools/dev/build-win-like-github.sh) | Windows installer and portable version, in the same steps as the original project |
| [`tools/dev/build-mac.sh`](https://github.com/rvenning/USDX/blob/encore/tools/dev/build-mac.sh) | Disk image for Apple Silicon, run it on a Mac |
| [`tools/dev/build-win.sh`](https://github.com/rvenning/USDX/blob/encore/tools/dev/build-win.sh) | Quick Windows build for development |

Where to find the new parts:

| What | Where |
|---|---|
| Drawing toolkit of the new look | [`src/base/UStage.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/UStage.pas) |
| Headliner: rules, live gig, screens | [`src/base/UCareer.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/UCareer.pas), [`src/screens/UCareerStage.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UCareerStage.pas), [`src/screens/UScreenCareer.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenCareer.pas) |
| Leaderboard, singer pages, finale | [`src/base/URanking.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/URanking.pas), [`src/screens/UScreenSongBoard.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenSongBoard.pas), [`src/screens/UScreenSinger.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenSinger.pas), [`src/screens/UScreenFinale.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenFinale.pas) |
| Cover grid and cover cache | [`src/screens/UScreenSongGrid.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenSongGrid.pas), [`src/base/UCoverCache.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/UCoverCache.pas) |
| Pitch tracker and the moving dot | [`src/base/UPitchTracker.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/UPitchTracker.pas), [`src/base/USingPitchView.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/USingPitchView.pas) |
| Main menu, results, scores while singing | [`src/screens/UScreenMainStage.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenMainStage.pas), [`src/screens/UScreenScoreStage.pas`](https://github.com/rvenning/USDX/blob/encore/src/screens/UScreenScoreStage.pas), [`src/base/USingHud.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/USingHud.pas) |
| Theme and skin | [`game/themes/Encore.ini`](https://github.com/rvenning/USDX/blob/encore/game/themes/Encore.ini), [`game/themes/Encore/Midnight.ini`](https://github.com/rvenning/USDX/blob/encore/game/themes/Encore/Midnight.ini) |
| Scripted test runs | [`tools/dev/run-script.sh`](https://github.com/rvenning/USDX/blob/encore/tools/dev/run-script.sh), [`src/base/UDevDriver.pas`](https://github.com/rvenning/USDX/blob/encore/src/base/UDevDriver.pas) |

## About UltraStar Deluxe
UltraStar Deluxe (USDX) is a free and open source karaoke game. It allows up to six players to sing along with music using microphones in order to score points, depending on the pitch of the voice and the rhythm of singing.
UltraStar Deluxe is a fork of the original UltraStar (developed by corvus5).
Many features have been added like party mode, theme support and support for more audio and video formats.
The improved stability and code quality of USDX enabled ports to Linux and macOS.

## License
GPL-2.0-or-later like the original, see [LICENSE](LICENSE). Fonts and images are listed in [ASSETS.md](ASSETS.md).
