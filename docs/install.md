# Installing: the details, and how to do it by hand

On Windows, follow the [step-by-step guide](step-by-step.md): its scripts do all of this for you. This page says what goes where, how to do it on a Mac or Linux, and how to turn single parts off.

Hush was built and tested on a **Kindle Paperwhite 4 (10th generation), firmware 5.18.1.1.1, with KOReader 2026.07**. Its layout scales to other portrait screens, but it has not been tried on other devices. Parts 1 and 2 of the guide say what can go wrong. Please read them first.

## What the scripts do

| Script | For | What it does |
|---|---|---|
| `tools\prepare.ps1` | A Kindle as it came from Amazon | Gets SpiderCat and KOReader from their official pages, puts them on the Kindle together with Hush, fills the drive, ejects it. The rest happens on the Kindle: see [Hands-free setup](#hands-free-setup-how-it-works). |
| `tools\install.ps1 -Everything` | A jailbroken Kindle with KOReader, the first time | Installs everything in the table below, the fonts, the dictionaries, the start at boot, and the reading settings (only if Hush isn't there yet). |
| `tools\install.ps1` | An update of Hush | Installs what is in the table below and leaves your settings, fonts and dictionaries alone. |
| `tools\fit-shield.ps1` | Another broken screen | Measures where the ghosts come from and sets the strips. |

`install.ps1` saves what is on the Kindle now to `device-backup\`, copies everything next to the old files, compares it, and only then puts it in place. If the cable comes out half way, the old version is still there. To go back to it: `tools\install.ps1 -Restore device-backup\hush-<date>`. With `-NoShield` it leaves out the shield, for a screen that is fine.

These are the parts, all in [`kindle-root/`](../kindle-root), in the same places as on the Kindle's drive:

| File | What it is |
|---|---|
| `koreader/plugins/hush.koplugin/` | The interface |
| `koreader/patches/1-hush-code.lua` | A quicker start: KOReader's program as one ready-made file |
| `koreader/patches/2-hush-speed.lua` | A quicker start: KOReader's action list waits until somebody needs it |
| `koreader/patches/2-hush-touch.lua` | The [ghost-touch shield](ghost-touch-shield.md). The same file cleans the screen piece by piece; without it, a page turn with Performance mode off is one full flash. |
| `koreader/koreader.sh` | KOReader's launcher with crash recovery and Hush's USB drive mode. It is based on the 2026.07 launcher; keep the original. |
| `koreader/hush-usb.sh`, `koreader/hush-usb-event.sh` | Look after the connection while a computer has the Kindle's drive. Both are needed, together with `koreader.sh`. |
| `koreader/hush-usb-line.lua` | Notes in `koreader/hush/line.log` which parts and programs of the Kindle were active when a connection dropped. The connection works without it. |
| `koreader/hush-watch.sh` | Restarts KOReader when it stands still for a minute while the Kindle is awake, and opens the same book again. See [the watcher](device-notes.md#the-watcher). |
| `koreader/settings.reader.lua`, `koreader/settings/gestures.lua` | Reading settings to begin with |
| `koreader/data/dict/` | Three English dictionaries: Wiktionary, WordNet, Webster 1913 |
| `fonts/` | 17 font families |
| `autosetup/koreader_autostart.conf` | The boot job that starts KOReader |

## By hand

### A Kindle as it came from Amazon

This is what `prepare.ps1` does, as commands for a terminal on a Mac or Linux. Run them in the folder of this project. They were tried on Linux, not on a Mac.

1. Plug the Kindle in. The file `system/version.txt` on its drive says which firmware it has: 5.16.3 to 5.19.5 is what SpiderCat is made for.
2. Get the two downloads and compare their checksums:

   ```sh
   curl -fL -o spidercat.azw3 https://kindlemodding.org/spidercat/spidercat.azw3
   curl -fL -o koreader.kpkg https://repo.kindlemodding.org/packages/koreader/artifacts/koreader_2026.7.2_kindlehf.kpkg
   shasum -a 256 spidercat.azw3 koreader.kpkg
   ```

   ```
   3e2e39221cae9e44385d4069aa57a1d5e539b176f831f24e740b158daa72294b  spidercat.azw3
   203f1c5f9c279d295ac7cbbf812e1c044a01f0eba28222e2b8f19486a243a1d4  koreader.kpkg
   ```

3. Copy everything to the Kindle. Set `K` to the place of its drive first:

   ```sh
   K=/Volumes/Kindle      # on Linux for example /media/$USER/Kindle
   mkdir -p "$K/autosetup/hush" "$K/documents"
   cp -R kindle-root/koreader kindle-root/fonts "$K/autosetup/hush/"
   cp kindle-root/autosetup/* "$K/autosetup/"
   cp koreader.kpkg "$K/autosetup/koreader.kpkg"
   cp "kindle-root/documents/Install KOReader.sh" spidercat.azw3 "$K/documents/"
   cp kindle-root/emergency.sh "$K/"
   rm -f "$K"/update*.bin
   find "$K/autosetup" "$K/documents" -name '._*' -delete    # hidden files that a Mac adds
   sync
   ```

4. Fill the free space of the drive to about 70 MB, so that no Amazon update comes in: [KindleModding explains how](https://kindlemodding.org/jailbreaking/prevent-auto-update/). Put the filler into a folder named `fill_disk`. The setup deletes that folder later.
5. Eject the Kindle, unplug it, and go on with [part 5 of the guide](step-by-step.md#5-two-things-on-the-kindle-itself).

### A jailbroken Kindle with KOReader

1. Save `koreader/koreader.sh`, `koreader/settings.reader.lua` and `koreader/settings/gestures.lua` from the Kindle's drive.
2. Copy the parts from the table above to the same places on the Kindle's drive. Leave out `2-hush-touch.lua` if your screen is fine.
3. To start KOReader with the Kindle, create an empty file `autosetup/START_AT_BOOT` on the drive as well. The launcher then installs the boot job at its next start.
4. Eject the drive and start KOReader. Hush opens on its Home screen.

### Fit the shield

[Part 6 of the guide](step-by-step.md#6-fit-the-shield-to-your-screen) explains the idea. By hand:

1. Leave the Kindle untouched for ten minutes with Hush on its Home screen.
2. Plug it in and open `koreader/hush/touchlog.csv`. Every line is one contact. The fourth value is its distance from the top edge in pixels, where the contact began.
3. In `koreader/settings.reader.lua`, add this after the line `return {`. Choose the strips so that they cover the ghosts with some room to spare. Each can be 56 to 224 pixels high, and both together at most 280. If there is such a block already, change that one.

   ```lua
       ["hush_touch"] = {
           ["bottom"] = 104,
           ["top"] = 168,
       },
   ```

With the threshold raised, few ghosts show up in the file. To see them all, add `["sensitivity"] = "light",` to the block for the measurement, and take it out again afterwards. That is what the script does, too.

## Hands-free setup: how it works

The ghosts made my Kindle's own screens unusable, so the setup after the jailbreak runs by itself:

1. The jailbreak has a boot job of its own that runs `emergency.sh` from the drive's root, as root, if that file is there. Ours starts `autosetup/autosetup2.sh` in the background.
2. `autosetup2.sh` deletes the filler and waiting updates, installs KOReader from `autosetup/koreader.kpkg` (no Wi-Fi needed), copies Hush from `autosetup/hush/` over it, and installs the boot job. Then it tidies up, removes `emergency.sh` and starts KOReader.
3. If a step fails, it is tried again at the next start, up to six times. The log is `autosetup/autosetup.log`.

The scripts were written for one device and firmware. Read them before you use them anywhere else.

## Fonts and dictionaries

Both are included. To make them again from their sources: `pip install fonttools`, then `python tools/fonts/build.py cache kindle-root/fonts`, and `sh tools/dicts/fetch.sh`. Where they come from and under which licences: [THIRD-PARTY.md](../THIRD-PARTY.md).

Your own fonts go into the folder `fonts` on the Kindle's drive, and other StarDict dictionaries into `koreader/data/dict`, each in a folder of its own.

## Turning things off

| To… | Do this |
|---|---|
| Pause the shield | More → Ghost-touch shield → Turn the shield off until restart |
| Turn the shield off | Create an empty file `koreader/hush-off` |
| Use plain KOReader | Delete `koreader/plugins/hush.koplugin` (or More → Device → KOReader menu for one visit) |
| Start KOReader without the ready-made program file | Create an empty file `koreader/hush/no-code` |
| Stop starting at boot | Create an empty file `koreader/AUTOSTART_OFF` |
| Stop restarting after crashes | Create an empty file `koreader/hush-no-respawn` |
| Stop the watcher from restarting a KOReader that stands still | Create an empty file `koreader/hush-no-watch` |
| Get a frozen Kindle going again | Hold the power button until the start-up picture appears (10 to 15 seconds), let go, wait two minutes |
| Get the Kindle's own interface | More → Device → Exit to Kindle home |
