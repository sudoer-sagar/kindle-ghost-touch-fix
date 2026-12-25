<div align="center">

# Hush

**A calm, Kobo-style reading interface for jailbroken Kindles, built for a screen that touches itself.**

![Hush on a Kindle Paperwhite](docs/images/hero.png)

</div>

My Kindle Paperwhite 4 developed **ghost touches**: pages turned by themselves, menus opened at random, and typing a Wi-Fi password was impossible. Instead of replacing the screen, I found the broken lines in the touch panel, raised the touch chip's threshold so that it stops seeing ghosts, put a filter behind it, and built a reading interface on [KOReader](https://koreader.rocks) that fits in the rest. Only two things had to be done on the broken screen: joining a Wi-Fi network and opening one book. Everything after that ran by itself.

> **Does your Kindle tap itself, too? Start here: [From ghost touches to a working Kindle, step by step](docs/step-by-step.md).** It begins with a Kindle as it came from Amazon and explains every step. Fonts, dictionaries and scripts are included.

Hush is the result: a quiet Home screen, a proper library, and a reading menu that stays out of the way. It aims to read like a Kobo, look like a Kindle, and run fast on six-year-old e-ink hardware.

## What it does

**Reading**
- Tap the right side of the page to turn forward, the left side to go back, and the middle for the reading menu. Left-handed and forward-only layouts are also available, and the first book you open shows a small map of the page.
- **Performance mode**, one switch on Home, in the settings and in the book's menu. Off: the screen is cleaned at every page and nothing of the last one stays behind. On: about twice as fast, and faint traces may stay. In dark mode too. It also overrides KOReader's own settings that flash the screen every so many pages or at a new chapter.
- **Navigate** panel: jump a chapter, ±10 pages, tap anywhere on the progress bar, and "Back to page N" after a jump. **See pages** shows four pages at a time to leaf through.
- **Turn pages by itself**, at your own reading speed, for hands that are busy. A touch pauses it, and it stops when nobody seems to be there.
- **Aa** panel: 20+ fonts, each shown in its own face, plus size, line spacing, margins and presets. A second page has boldness, alignment, paragraph style, hyphenation, **contrast** for thin fonts, and the book's own fonts. "Use for new books" saves it all.
- Time left in the chapter and the book, worked out from your own reading speed, and how long the next chapter takes as this one ends.
- **Page info** (clock, chapter, pages left) can be cut down to the page number or hidden completely.
- Tap the top-right corner to bookmark a page. The **Notes** panel lists every bookmark and highlight (each is written to the disk at once), and **Save my notes** exports them as Markdown, for one book or all of them.
- **Finished** card at the end of a book: how long you read it, a star rating, and the next book in the series.
- **Where you left off:** after a day and a half away, a card with the last lines before this page. After a week it also has your last highlight.
- Hold a word for its meaning in one or two plain lines, from three offline English dictionaries; all dictionaries are one tap further. Hold a name and **Who is this?** shows where it has come up so far, and nothing from later pages.
- Hold several words to highlight them, add a note or look them up, on one small card that keeps clear of the words. Footnotes open in a pop-up.
- Dark mode, a light panel, and an on-demand screen clean.

**Library**
- Continue-reading card, a daily reading goal, a streak, and recent covers on Home.
- List or cover grid, with filters (unread, reading, finished) and sorting (recent, title, author, progress, date added, size).
- Authors, series and collections, plus search and book details with the description.

**Getting books on**
- **Cable:** plug the Kindle into a computer and it connects by itself after ten seconds (*Keep reading* says no). Copy books, eject, and Hush comes back. A cable that drops out for a moment no longer ends the connection: Hush takes it up again.
- **Wi-Fi:** open the address Hush shows in any browser on the same network and drop files in. No app, no account. The same page lets you download your saved notes.
- **Free catalogues:** Project Gutenberg, Standard Ebooks, any OPDS feed, and Calibre. A list opens with one question to the server instead of KOReader's six, and **Search…** is its first entry.

**Under the hood**
- **Ghost-touch shield:** three of the panel's 26 sensor lines are dead and two are weak, and that is where the ghosts come from. Hush raises the touch chip's own threshold (from 78 to 126: no ghost in 255 seconds, where there were 7 in 145 before), keeps everything you can tap away from the broken lines, and checks each remaining contact before it can act. Nothing is changed for good: the chip forgets the setting whenever it is switched off, and Hush sets it again after every wake. [How it works](docs/ghost-touch-shield.md)
- **Quick:** in Performance mode text pages change with e-ink's fast refresh (about 0.3 seconds from tap to page) and are cleaned up right after. Home is on the screen about 4 seconds after KOReader starts. The reading code and fonts are loaded while Home is idle, so the first book of the day opens about as fast as the next one.
- **The network never holds up the app:** the Wi-Fi switch, catalogs and downloads run in helper processes. While a server does not answer, a message says what is going on, a tap on it stops the wait, and the power button keeps working.
- **Crash recovery:** KOReader is restarted if it ever crashes, and a book that fails to open at start-up can't cause a crash loop. A watcher also starts KOReader again when it stands still for a minute while the Kindle is awake, and opens the same book.
- **Starts at boot**, including on a charger.
- **Light on resources:** the library index and covers are cached, cover work runs in the background, and twenty-seven unused KOReader plugins are switched off.

See [Kobo features vs. Hush](docs/kobo-feature-parity.md) for the full comparison.

## Screens

| | | |
|---|---|---|
| ![Home](docs/images/home.png) | ![Library](docs/images/library.png) | ![Cover view](docs/images/covers.png) |
| **Home** | **Library** | **Cover view** |
| ![Reading menu](docs/images/menu.png) | ![Aa panel](docs/images/aa.png) | ![Fonts](docs/images/fonts.png) |
| **Reading menu** | **Aa: text settings** | **Fonts** |
| ![Finished](docs/images/finished.png) | ![Welcome back](docs/images/welcome.png) | ![Reading stats](docs/images/stats.png) |
| **Finished** | **Welcome back** | **Reading stats** |

*Screenshots are from KOReader's Linux build at the Kindle's resolution, with the made-up demo library from [`tools/demo`](tools/demo).*

## Install

Choose **Code**, then **Download ZIP** on this page, extract it, plug the Kindle in and run one of these in the folder (on Windows). The [step-by-step guide](docs/step-by-step.md) explains each of them, and what can go wrong.

| Your Kindle | Command |
|---|---|
| As it came from Amazon, firmware 5.16.3 to 5.19.5 | `powershell -ExecutionPolicy Bypass -File tools\prepare.ps1` |
| Jailbroken, with KOReader 2026.07 | `powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Everything` |
| Has Hush, and there is a new version | `powershell -ExecutionPolicy Bypass -File tools\install.ps1` |
| Has Hush, and the shield should fit your own broken lines | `powershell -ExecutionPolicy Bypass -File tools\fit-shield.ps1` |

Add `-NoShield` to the first three if your screen is fine and you only want the app. `install.ps1` keeps a copy of what was there before, checks every file, and can put the old version back. By hand, on a Mac or Linux: [install.md](docs/install.md#by-hand).

Hush was made for one Kindle, a Paperwhite 4 with firmware 5.18.1.1.1. [What was tested, and what was not](docs/step-by-step.md#10-what-was-tested-and-what-was-not)

## Repository

| Path | What's there |
|---|---|
| [`docs/step-by-step.md`](docs/step-by-step.md) | The guide: from a Kindle that taps itself to a working one |
| [`kindle-root/`](kindle-root) | Files exactly as they go on the Kindle's drive, with 17 font families and three dictionaries |
| [`tools/`](tools)`*.ps1` | `prepare`, `install` and `fit-shield`: the scripts from the guide |
| [`kindle-root/koreader/plugins/hush.koplugin/`](kindle-root/koreader/plugins/hush.koplugin) | The interface (Lua) |
| [`kindle-root/koreader/patches/2-hush-touch.lua`](kindle-root/koreader/patches/2-hush-touch.lua) | The ghost-touch shield |
| [`research/ghost-touches/`](research/ghost-touches) | The touch recorder, a recording and the first analysis |
| [`tools/emulator/`](tools/emulator) | Headless KOReader test runner and the test suites ([testing guide](docs/testing.md)) |
| [`tools/bench/`](tools/bench) | The touch bench: fingers against ghosts in simulated time |
| [`tools/sim/`](tools/sim) | The launcher, boot job, USB helper and watcher, tried out on a PC |
| [`tools/demo/`](tools/demo) | Demo library generator and the screenshot frame |
| [`tools/fonts/`](tools/fonts), [`tools/dicts/`](tools/dicts) | Where the fonts and dictionaries come from, to make them again |
| [`docs/device-notes.md`](docs/device-notes.md) | Notes from setting up this particular Kindle |

## Credits

- [KOReader](https://github.com/koreader/koreader) does the real work: rendering, dictionaries, statistics, OPDS and much more. Hush is a plugin and a patch on top of it.
- The jailbreak is [SpiderCat](https://kindlemodding.org/jailbreaking/SpiderCat/) by sparklerfish. It and the tools around it come from [KindleModding](https://kindlemodding.org).
- The fonts are by their designers, under the SIL Open Font License.
- The dictionaries are from the Wiktionary community, Princeton's WordNet and the GNU Collaborative International Dictionary of English.

Sources and licences of everything that is not mine: [THIRD-PARTY.md](THIRD-PARTY.md)

## Licence

[AGPL-3.0](LICENSE), the same as KOReader. Fonts and dictionaries have [their own licences](THIRD-PARTY.md).
