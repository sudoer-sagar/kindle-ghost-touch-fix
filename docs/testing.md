# Testing Hush without a Kindle

Every change to Hush is tried first in KOReader's own Linux build. It runs without a window under Linux or WSL, with the Kindle's screen size (1072 × 1448, 300 dpi). The tests use the same way in as the Kindle: raw touch events go into KOReader's input code, through the shield, and on to the gesture detector and the screens.

What the emulator can't show: speeds, the look of e-ink refreshes, the real touch panel, USB and sleep. Those were measured on the device.

## Set up

```sh
tools/emulator/setup.sh                     # downloads KOReader 2026.07.1 for Linux into ~/koemu
python tools/demo/make_library.py ~/koemu/home/books kindle-root/fonts   # 12 made-up demo books (needs: pip install pillow)
```

## Run the tests

```sh
JOBS=12 bash tools/emulator/run-all.sh      # all of them, twelve side by side, about four minutes
bash tools/emulator/run-all.sh taps hold    # only these
```

Each test prints what it checks and ends in `RESULT PASS` or `RESULT FAIL`. Logs and pictures are in `~/koemu-run/<n>/`.

| Test | What it checks |
| --- | --- |
| `first` | The very first start, with nothing but the settings that go on a Kindle: no message in the way, the first book, reading is counted |
| `pages-library`, `pages-more`, `pages-reader` | Every page and card: nothing leaves the screen, everything is big enough to tap. Takes a picture of each |
| `taps` | Reading with real touches: tap zones, swipes, strips, the menu, text size |
| `hold` | Press and hold on a word, dragging to mark a sentence, a resting thumb |
| `refresh`, `refresh-on`, `refresh-more` | What is sent to the panel with Performance mode off (one clean refresh for every new view) and on (text fast first, smoothed a moment later), in light and dark mode |
| `performance` | The switch itself: Home, settings, inside a book, and after a restart |
| `start` | The quicker start: what is loaded when, and that nothing is missing afterwards |
| `reader2`, `reader3` | The Aa card; bookmarks, exporting notes, the restart question |
| `cards`, `choices` | Tips, contrast, the Finished card, Welcome back; every kind of choice card |
| `recap` | "Where you left off": when it comes, when it stays away, and that its lines are the ones before the page |
| `who` | "Who is this?": counts, first and last place, never a later page (makes its own books with `who-books.py`) |
| `simpleword`, `words` | The simple answer for a held word; My words |
| `wordcard` | The answers themselves, 69 words on real pages: contractions ("wouldn't"), old forms, plurals, accents, names in the middle of a sentence (about a minute and a half) |
| `mark`, `mark2` | The highlight card: every button, notes, changing the length, words over two pages |
| `handsfree` | Pages that turn by themselves: pace, pause, every way they stop |
| `seepages` | Four pages at a time; the next chapter's length |
| `transfer` | Sending books over Wi-Fi: the code, refused files, broken requests, leaving during an upload |
| `usbconnect` | A computer or a charger on the cable, asleep and awake; every way a session can end and what Hush says then |
| `fixes`, `repairs` | One check for each bug found in reviews |
| `replay` | The recording from the damaged panel, with and without the shield |
| `net` | The network never holds up the app: catalogs that answer late, never or half, downloads, "is there internet?", the message with "Tap to stop" |
| `net2` | Catalogs, the rarer ways: "Download all", "Sync" with a late, a silent and a refusing catalog, names that only the server knows, halves of books left behind; searching a catalog, and one whose search file is missing |
| `wifi` | Switching Wi-Fi on and off: the Kindle's services may take their time, the app does not wait for them |
| `transfer2` | Sending books over Wi-Fi when senders are slow or lost, addresses are wrong, and a new number is needed after too many tries |
| `alive` | Signs of life for `hush-watch.sh`, and the place in the book: written down while reading, in quiet moments |
| `standstill`, `standstill2` | The start after the watcher has ended a KOReader that did not react: the same book again, with a word about it; a second standstill within a quarter of an hour opens Home instead |
| `override` | KOReader's own flash settings (every so many pages, at a new chapter): Performance mode decides, not they |
| `life` | Everyday reading with page information hidden: the book menu, Navigate and hands-free pages |
| `robust` | The power button while words are being marked, and the mark that says Home may have crashed KOReader |
| `sorting` | A messy library: accents, "Chapter 2" before "Chapter 10", books without an author, thumbnails without a picture, a broken PDF |
| `stress` | Thousands of random gestures |

KOReader's program as one file (`patches/1-hush-code.lua`) needs several starts in a row and has a script of its own, about a minute: the file is made, used, and refused when it is damaged, cut off, from another version, or when a start with it failed.

```sh
bash tools/emulator/code-test.sh
```

Not in the default run: `usbreader`, `lastcrash`, `normalopen`, `crashnote`, `allbooks` (start one with `RESET=1 tools/emulator/emu.sh "$PWD/tools/emulator/tests/usbreader.lua" 60`).

`strips` checks the layout with strips of another size, for other broken panels:

```sh
HUSH_SET='["hush_touch"] = { top = 56, bottom = 224 },' RESET=1 tools/emulator/emu.sh "$PWD/tools/emulator/tests/strips.lua" 70
```

## The touch bench

The shield alone, in simulated time (a few seconds for all 61 checks):

```sh
bash tools/bench/run.sh
```

A scenario is a few lines: fingers and ghosts with place, size and time, and the gestures that should come out. A recording (`.csv`) can be given in the same way. How to write one is explained at the top of [`touchbench.lua`](../tools/bench/touchbench.lua).

## Shell scripts

The USB helper, the watcher and the boot job can't run on a PC as they are. The simulations rewrite their paths, stand in for the Kindle's tools, and play what happens on the cable five times as fast. (In Linux or WSL, with `python3`, `bc` and `dash`.)

```sh
python3 tools/sim/usb-replay/replay.py                   # 45 histories: ejects, blinks, dead ports, pulled cables, sleeping computers, "Safely remove"
python3 tools/sim/usb-replay/replay.py --udev parallel   # the same, with the Kindle's events running into each other
python3 tools/sim/usb-replay/fuzz.py kindle-root/koreader gen 0 24 serial    # 24 random ones
bash tools/sim/bootjob-sim.sh    # battery, charger, computer, switched off, KOReader fails to start
sh tools/sim/bootjob-sync-sim.sh "$PWD/kindle-root/koreader/koreader.sh"    # keeping the installed boot job up to date
bash tools/sim/line-sim.sh     # the recorder for a line that drops (about 15 seconds)
bash tools/sim/watch-sim.sh    # the watcher against made-up apps: fine, hanging, busy, held, a sleeping Kindle, and more (about 45 seconds)
```

## The setup scripts

On Windows, about a minute each. The pretend Kindle is a folder with a drive letter of its own.

```powershell
powershell -ExecutionPolicy Bypass -File tools\sim\setup-sim.ps1
powershell -ExecutionPolicy Bypass -File tools\sim\install-sim.ps1
```

- `setup-sim.ps1`: `prepare.ps1` on a Kindle as it came from Amazon (also with the wrong firmware or a changed download), `install.ps1 -Everything` on a jailbroken one, and `fit-shield.ps1` with made-up ghosts.
- `install-sim.ps1`: `install.ps1` the first time, over an older version, with a drive that is full or goes away, with files that are locked, and back again.

What happens on the Kindle after the jailbreak, in Linux or WSL (a few seconds). It takes a folder that `prepare.ps1` has filled, or makes one itself:

```sh
bash tools/sim/autosetup-sim.sh
bash tools/sim/autosetup-sim.sh "" /path/to/the/folder
```

## On the device

- `koreader/crash.log`: KOReader's messages. Hush's own lines begin with `Hush:`.
- `koreader/hush/touchlog.csv`: every contact the shield saw and what it did with it.
- `koreader/hush/stuck.log`: what the watcher saw when it ended a KOReader that did not react (see [the watcher](device-notes.md#the-watcher)).
- `/var/tmp/hush-start.log`, `/var/tmp/hush-boot.log`: how long each part of the last start took (gone after a restart).
