# Ghost touches on a Kindle Paperwhite 4: the cause, and what stops them

Some Kindle Paperwhite 4 panels report taps and swipes that nobody made. On this one, pages turned by themselves and the Kindle's own home screen could not be used at all. This page explains what is broken, what Hush does about it, how that was checked, and what it can't do.

The code is one KOReader patch: [`kindle-root/koreader/patches/2-hush-touch.lua`](../kindle-root/koreader/patches/2-hush-touch.lua). To set it up on your own Kindle, follow the [step-by-step guide](step-by-step.md).

![Map of the screen: all ghost touches start near the top or the bottom edge, real taps are spread over the rest](images/ghost-map.svg)

## The cause

The touch chip (Goodix GT967) reads the glass as a grid of 14 drive lines and 26 sense lines. The sense lines run across the screen, 55.7 pixels apart. Reading the chip's raw values showed the damage directly:

| Sense lines | Place on the screen | Raw value (healthy: about 2100) | Effect |
| --- | --- | --- | --- |
| 0 to 2 | top, y 0 to 167 | 0 to 59 | dead: a finger is never felt above y ≈ 190, and the open lines pick up noise |
| 3 to 23 | the rest | about 2100 | fine |
| 24 and 25 | bottom, y 1336 to 1448 | 717 and 1325 | weak |

That gives two kinds of ghosts:

- **Big ones at the top**, always at y = 74 (the middle of the dead lines), reported size 36 to 122, anywhere from left to right. Some last for seconds or minutes.
- **Small ones at the bottom**, at y 1377 to 1445, size 6 to 22. Now and then one of them hops into the page.

The chip follows only two contacts at a time. A ghost that sits at the edge therefore also takes a place away from real fingers. Filtering in software can't give that place back, so the chip itself has to stop seeing ghosts.

## 1. The chip: a higher threshold

The chip reports a contact when its signal passes a threshold (`Touch_Level`), and lets it go below a second one (`Leave_Level`). Amazon's values are 78 and 50. A finger's signal is far above that, a ghost's is not. Counted on the device, with nobody touching it:

| Touch / leave | Ghosts | Time |
| --- | --- | --- |
| 78 / 50 (Amazon's) | 7 | 145 s |
| 100 / 72 | 31 | 145 s |
| 108 / 80 | 6 | 110 s |
| 117 / 89 | 1 | 110 s |
| **126 / 98 (Hush: Normal)** | **0** | 255 s |
| 140 / 110 | 0 | 110 s |

126 / 98 is also what the chip's own charger mode uses for fingers. If ghosts show up on the dead lines anyway, Hush goes up a step by itself (140 / 110, then 154 / 122) and comes back down after a day. "Firm" in the settings starts higher (150 / 120), "Light" leaves Amazon's values alone.

The setting lives in the chip's working memory. Switching the panel off, sleep and a restart all bring Amazon's values back, so nothing permanent is changed. Hush writes it again after every wake.

## 2. The filter

Each contact is judged before KOReader's gesture code sees it.

- **Where it begins.** The dead strip at the top (168 px) and the weak one at the bottom (104 px) are not part of the page any more. They show the clock, the title and the progress. A contact that begins there is ignored, even if it moves into the page later.
- **How big it is.** In the recordings, real fingers have size 20 to 68, and ghosts that got into the page 4 to 12.
- **How it behaves.** Very short blips, contacts that sit perfectly still for 20 seconds, and spots that keep firing are ignored.
- **A line that begins to fail.** Fingers never tap at exactly the same height again and again, a broken sensor line does. Six taps within three minutes on one height, spread across the page, and that height (9 pixels) is ignored until it has been quiet for three minutes. The chip's threshold goes up a step as well. This is for the day another line of this panel gives out.
- **Fingers get through anyway.** A swipe that begins in the bottom strip counts if it is strong and moves like a swipe. A thumb resting at the side doesn't block the finger that taps. When a ghost takes over a finger's place on the panel, the finger's tap still counts.

If KOReader's gesture code ever fails on a sequence it doesn't expect, the touch state is cleared and the app goes on.

## 3. A fresh start for the panel

Some ghosts never let go, and two of them take both of the chip's places. When two hold the panel for 5 seconds, one for 20 seconds, or 12 come within half a minute, Hush switches the panel off and on again, the way the Kindle itself does at every sleep and wake. It takes a quarter of a second and nothing on the screen changes. It happens at most once a minute, less and less often if it doesn't help, and never while a finger is down. More → Ghost-touch shield has a button for it, and a switch to turn the automatic one off.

## 4. The layout

Nothing that can be tapped lies in the strips. That matters most at the top: a finger can't be felt there at all.

## How it was checked

- **Recordings.** About 420 contacts recorded on the device. None of the ghosts began inside the page; 7 got into it, all of them from the bottom strip. Replayed through the filter, the ghost recordings give no gesture. The recording with a person in it gives exactly the 18 gestures that person made.
- **Attack bench** ([`tools/bench`](../tools/bench)): 61 checks in simulated time, written to break the filter: ghosts during a swipe, ghosts and fingers that change places, a stuck ghost, a resting thumb, quick page turning, a line that begins to fail. All 61 pass.
- **On the device, reading.** A test program played 100 finger taps into KOReader's touch code while the real panel was live. Exactly 100 pages turned and none by itself. The panel made 13 ghosts in the first seconds, before the threshold was up; all were in the strips and all were stopped.
- **On the device, sleeping.** Ten sleep and wake cycles with the app running: the threshold was back within 5 seconds each time, one ghost appeared, none got through. The final version was checked once more in the same way with 28 taps and three cycles: 28 pages, nothing by itself.

## What it can't do

- The top 13 % of the glass stays blind (a finger is never felt above y ≈ 190 of 1448). That is a broken panel, not a setting.
- In the first seconds after a start or a wake the chip still has Amazon's threshold. Ghosts can appear then, and the filter alone has to stop them.
- Two ghosts at the same moment can still hide a finger, because the chip follows only two contacts. With the higher threshold this has not been seen.
- The Kindle's own screens, outside KOReader, are not protected. That's why Hush starts by itself and stays in front.
- If more sensor lines fail, the strips have to grow: [fit the shield again](step-by-step.md#6-fit-the-shield-to-your-screen). Beyond 280 pixels for both strips together there is not enough room left for the app's own pages.

## Using it on another Kindle

The filter works on any Kindle that runs KOReader, but the strips and sizes fit this panel. [`tools/fit-shield.ps1`](../tools/fit-shield.ps1) measures where your ghosts come from and sets the strips ([how to](step-by-step.md#6-fit-the-shield-to-your-screen)). The chip part only runs when it finds this chip driver's service node and a settings block of the expected length and version with a valid checksum. Otherwise it leaves everything alone.

## Corrections

An earlier version of this page said that every ghost sits on one exact row, that ghosts and fingers look the same in size, and that restarting the touch driver at every start cures them. All three were wrong: only the big ghosts sit on one row, size does tell most of them apart, and that restart was never confirmed on the device and has been removed. (**Reset the touch panel** in the settings is something else: it switches the panel off and on, the way sleep does. That one was tested.)
