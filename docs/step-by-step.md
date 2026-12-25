# From ghost touches to a working Kindle, step by step

This is for you if your Kindle taps itself: pages turn on their own, menus open, letters type themselves. It starts with a Kindle as it came from Amazon and ends where mine is now: no ghost touches in the way, a reading app that starts by itself, fonts, dictionaries, and books over the cable or Wi-Fi.

Plan about an hour. Most of that is waiting.

**On this page**

1. [Is this your problem?](#1-is-this-your-problem)
2. [What you need, and what can go wrong](#2-what-you-need-and-what-can-go-wrong)
3. [Get this project onto your computer](#3-get-this-project-onto-your-computer)
4. [Prepare the Kindle (on the computer)](#4-prepare-the-kindle-on-the-computer)
5. [Two things on the Kindle itself](#5-two-things-on-the-kindle-itself)
6. [Fit the shield to your screen](#6-fit-the-shield-to-your-screen)
7. [Using it](#7-using-it)
8. [When something goes wrong](#8-when-something-goes-wrong)
9. [Going back](#9-going-back)
10. [What was tested, and what was not](#10-what-was-tested-and-what-was-not)

Is your Kindle jailbroken already? Then read parts 1 to 3 and go to [Already jailbroken](#already-jailbroken).

## 1. Is this your problem?

![Map of the screen: all ghost touches start near the top or the bottom edge, real taps are spread over the rest](images/ghost-map.svg)

Some touch screens get broken or weak sensor lines, mostly near an edge. The touch chip picks up noise there and takes it for a finger. On my Kindle Paperwhite 4, three of 26 lines were dead and two were weak. [The whole story is here](ghost-touch-shield.md).

**Try the simple things first.** They cost nothing, and if one of them helps, you don't need this guide.

- Take off the case and any screen protector. Clean the screen with a soft, dry cloth.
- Does it only happen while charging? Try another charger and cable.
- Restart the Kindle: hold the power button until the start-up picture (a boy under a tree) appears, then let go.
- Is it under warranty? Ask Amazon first. This is a hardware fault, and a jailbreak may cost you the warranty.

**What this project can do.** It makes the touch chip less sensitive to noise, ignores every touch that begins on a broken line, and keeps all buttons away from those lines.

**What it can't do.** It doesn't repair the glass. A place that no longer feels your finger stays that way, and Amazon's own screens stay as they are. If the middle of your screen is dead, you need a new screen.

## 2. What you need, and what can go wrong

- **A Kindle with firmware 5.16.3 to 5.19.5.** That is the range of the jailbreak used here, SpiderCat. The script in part 4 reads the version for you, so you don't have to find it in the menus. Everything here was made and tried on one device: a **Paperwhite 4 (10th generation, 2018) with firmware 5.18.1.1.1**. Other models may work, but nobody has tried them. The [Jailbreaking Wizard](https://kindlemodding.org/jailbreak-wizard.html) on kindlemodding.org says which jailbreak fits which Kindle.
- **A Windows PC.** On a Mac or Linux you can do the same by hand: [install.md](install.md#by-hand).
- **A USB cable that also carries data.** Some only charge.
- **Wi-Fi.** A phone's hotspot is best, see part 5.

Read this before you start:

- **Amazon does not support any of this.** Something can go wrong, and then the Kindle may need [recovery](https://kindlemodding.org/jailbreaking/faq/kindle-recovery.html). You do this at your own risk.
- **Books bought from Amazon stay in Amazon's app.** Most of them are locked to it. The new reading app, KOReader, opens EPUB, PDF, MOBI, FB2, CBZ, TXT and others without a lock. (It can't open AZW3 or KFX. [Calibre](https://calibre-ebook.com) turns unlocked ones into EPUB.)
- **Save what you care about.** Plug the Kindle in and copy its `documents` folder to your computer. Your highlights are in `My Clippings.txt` in that folder.

## 3. Get this project onto your computer

1. At the top of this project's page, choose **Code**, then **Download ZIP** (about 60 MB; the fonts and dictionaries are in it).
2. Right-click the ZIP file and choose **Extract All**.
3. Open the new folder until you see `README.md` and the folders `docs`, `kindle-root` and `tools`.
4. Click into the address bar at the top of that window, type `powershell` and press Enter. A window for commands opens. Paste the commands from this guide there and press Enter.

## 4. Prepare the Kindle (on the computer)

1. Plug the Kindle in and wait until its drive shows up in Explorer. You don't have to tap anything for that. If the Kindle has a passcode, enter it first.
2. Run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\prepare.ps1
   ```

3. Wait until it says that the Kindle is ejected. Then unplug it.

This is what the script does:

- It reads the firmware version and stops if the jailbreak is not made for it.
- It downloads SpiderCat and KOReader from kindlemodding.org, and checks that they are the exact files I used.
- It copies them to the Kindle, together with Hush (the app from this project), fonts, dictionaries and the setup that will run later. Every file is compared after copying.
- It removes an Amazon update that is waiting, and fills the free space, so that no new one can come in. The setup gives the space back later. Filling takes a few minutes for each gigabyte: 15 to 30 minutes on an 8 GB Kindle, one to two hours on one with 32 GB. To skip it, add `-NoFill`. Then don't leave a pause between the two steps in part 5.

Nothing on the Kindle has changed yet, apart from new files on its drive.

## 5. Two things on the Kindle itself

This is the only part that needs the broken screen. Ghosts come and go: if they get in the way, press the power button once to switch the screen off, wait a little, switch it on and try again. Joining the Wi-Fi was the hardest step of all for me. It took about twenty minutes of attempts, so don't give up early.

**First: Wi-Fi.** The jailbreak needs a connection. Choose the way with the least tapping:

- **A network the Kindle already knows.** It joins by itself.
- **Your phone as that network.** Give your phone's hotspot the same name and password as a Wi-Fi network the Kindle knew before. It joins by itself.
- **A hotspot without a password.** One tap on its name, and no typing. Switch it off afterwards.

**Second: open the book "SpiderCat" in the library.** It can take a minute until the book shows up.

1. For some seconds the page is blank. Then lines of text run down the screen, and the Kindle restarts by itself. If a message about an application error comes up, ignore it. Leave Wi-Fi on until the restart.
2. Now **leave the Kindle alone for about ten minutes**, and don't plug it into the computer. After the restart you first see Amazon's usual screen again. That is normal. Half a minute later, short messages near the bottom of the screen tell you what is going on: *Freeing storage*, *Installing KOReader*, *Installing Hush*, *All done*.
3. Hush opens with its Home screen.

![Home screen](images/home.png)

You can switch the hotspot off. From now on the Kindle starts with Hush, and Amazon's updates are blocked.

Nothing happens? See [part 8](#8-when-something-goes-wrong).

### Already jailbroken

Your Kindle needs KOReader 2026.07. If you don't have it yet, install it the way [KindleModding describes it](https://kindlemodding.org/jailbreaking/whats-next/getting-koreader/). Then plug the Kindle in, wait until its drive shows up, and run:

```powershell
powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Everything
```

It saves what is on the Kindle now to the folder `device-backup`, and installs Hush, the shield, fonts, dictionaries and reading settings. Your old launcher and settings stay on the Kindle as well, with `.pre-hush` at the end of their names. Unplug the Kindle and start KOReader once. After that it starts by itself.

Is your screen fine, and you only want the app? Add `-NoShield`.

## 6. Fit the shield to your screen

The shield turns two strips of the screen, at the top and at the bottom, into places that ignore touches. Out of the box they have the size that fits *my* broken lines. Yours may be somewhere else, so let the Kindle tell you. It writes down every touch; if nobody touches it for ten minutes, all of them are ghosts.

1. Plug the Kindle in. Hush connects by itself after about half a minute.
2. Run this. It gets the measurement ready and ejects the Kindle:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\fit-shield.ps1
   ```

3. Unplug the Kindle, lay it on a table for ten minutes, and keep your hands off. Don't wait much longer than that, because after fifteen minutes it falls asleep.
4. Plug it in again, wait until it has connected, and run the same command once more.

It lists the ghosts line by line, sets the strips and switches the shield back to full strength. On my Kindle that would look like this:

```
  line  1  y   56 to  110    12  ############
  line 24  y 1337 to 1391     3  ###
  line 25  y 1392 to 1447     9  #########
Set: 168 pixels at the top and 112 at the bottom are strips now.
```

- **"Too few ghosts":** good. The strips stay as they are. Measure again on a bad day.
- **Ghosts in the middle of the page:** strips can't help there, but the chip's higher threshold stops most of them. If pages still turn by themselves, open **More → Ghost-touch shield** on the Kindle and choose **Firm**.
- **You want to choose the size yourself:** `tools\fit-shield.ps1 -Top 168 -Bottom 104` sets both strips, in pixels. Each can be 56 to 224 pixels high, and both together at most 280.

## 7. Using it

**In a book.** Tap the right side to go on, the left side to go back, and the middle for the menu. Hold a word for its meaning.

**Books from the computer.** Plug the Kindle in and it connects by itself after a short wait. Copy books into `documents`. Then eject the drive (right-click it in Explorer, **Eject**) and unplug. Hush comes back by itself.

**Books without a cable.** *Discover → Send books over Wi-Fi* shows an address. Open it in the browser of your phone or computer and drop the books there. *Discover* also has free catalogues, for example Project Gutenberg.

**Fast or clean.** The switch **Performance mode** is on Home, in the settings and in the book's menu. Off: every page is drawn without traces of the last one. On: pages turn about twice as fast, and faint traces may stay.

**Amazon's own screens.** *More → Device → Exit to Kindle home*. There is no shield there, so the ghosts are back. To return to Hush, restart the Kindle (next part).

**Don't update KOReader on its own.** Hush's launcher was made for version 2026.07, and an update would replace it.

**A new version of Hush.** Download this project again, plug the Kindle in and run `tools\install.ps1`. Your settings and books stay.

## 8. When something goes wrong

**The picture is frozen, or nothing reacts.** Hold the power button for 10 to 15 seconds until the start-up picture appears, then **let go**. Don't keep holding: it would restart again and again. A start takes a little over two minutes, and that picture is there for most of it. If nothing happens at all, the battery may be empty: charge for half an hour and try again.

| What you see | What to do |
|---|---|
| `prepare.ps1` finds no Kindle | Is its drive in Explorer? If not: try another cable or USB port, and unlock the Kindle if it has a passcode. |
| "Running scripts is disabled on this system" | Use the command exactly as written here, with `-ExecutionPolicy Bypass`. |
| `prepare.ps1` says the firmware is not in the range | Nothing was changed. Ask the [Jailbreaking Wizard](https://kindlemodding.org/jailbreak-wizard.html) for another way, then use [Already jailbroken](#already-jailbroken). |
| `prepare.ps1` says the checksum differs | The file on the official page is newer than the one I used. Read [its page](https://kindlemodding.org/jailbreaking/SpiderCat/) first. To use it, add `-Anyway`. |
| Nothing happens after opening "SpiderCat" | Is Wi-Fi connected, and not just switched on? Close the book and open it again. The [official page](https://kindlemodding.org/jailbreaking/SpiderCat/) has more help. |
| "abort: no-firm" | This jailbreak doesn't know your firmware. |
| The Kindle restarted, but after 15 minutes Hush is not there | Restart it as described above. The setup tries again at every start, up to six times. If that doesn't help, plug the Kindle in and read `autosetup\autosetup.log`. |
| Hush is there, but pages still turn by themselves | Do [part 6](#6-fit-the-shield-to-your-screen). Then **More → Ghost-touch shield**: choose **Firm**, or **Reset the touch panel**. |
| Taps are not noticed | Near the top or bottom edge: that is one of the strips. Everywhere: choose **Light** on the same page. |
| The drive doesn't show up on the computer | Leave the cable in and restart the Kindle as described above. The drive appears after about half a minute and stays until you eject it. |
| The connection to the computer drops | Hush takes it up again by itself, mostly within five seconds. If it happens often, try another cable and a USB port directly on the computer. |
| Hush doesn't start any more | Plug the Kindle in while it restarts, so that its drive shows up. Then run `tools\install.ps1` once more. If it began after an update, put the older version back: `tools\install.ps1 -Restore device-backup\hush-<date>`. |

Still stuck? Open an issue on this project's page. Say which Kindle and firmware you have and what you saw. The files `autosetup\autosetup.log` and `koreader\crash.log` from the Kindle's drive help. Look through them first: they can contain titles of your books.

## 9. Going back

- **Turn off the shield:** create an empty file `hush-off` in the Kindle's folder `koreader`.
- **Start with Amazon's own screen again:** create an empty file `AUTOSTART_OFF` in the same folder. Delete the file to undo it.
- **Plain KOReader without Hush:** delete the folder `koreader\plugins\hush.koplugin` and the files in `koreader\patches` that have `hush` in their names. Rename `koreader.sh.pre-hush` back to `koreader.sh`.
- **The touch chip:** nothing to do. It forgets the new threshold every time it is switched off, also when the Kindle sleeps.
- **The jailbreak itself:** ask [kindlemodding.org](https://kindlemodding.org/jailbreaking/) how to remove it from your version.

## 10. What was tested, and what was not

**On my Kindle** (Paperwhite 4, firmware 5.18.1.1.1):

- The way from Amazon's software to a running KOReader: with the same jailbreak file, the same KOReader package and the same setup script, on 12 December 2026. Wi-Fi and opening the book were done by hand, everything else ran by itself.
- Hush, the shield, the USB connection and the installer: in daily use since then, with [many tests](testing.md).
- The shield: with the higher threshold there was no ghost in 255 seconds without a touch; before, there were 7 in 145 seconds.

**Only on a pretend Kindle on a PC:**

- `prepare.ps1` as it is now. On 12 December I copied the files by hand, and Hush came later. Now it is all one step.
- The very first start after that, with nothing else on the Kindle.
- `install.ps1 -Everything`.
- `fit-shield.ps1`, with made-up ghosts, and Hush with strips of other sizes.

**Not at all:** other Kindle models, other firmware versions, a Mac.

If you try one of these, please tell me how it went.
