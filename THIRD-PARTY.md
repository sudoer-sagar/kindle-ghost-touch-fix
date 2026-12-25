# What is in this project, and whose it is

Hush itself (the plugin, the patches, the scripts, the tools and the documentation) is under the [AGPL-3.0](LICENSE), the same as KOReader. Some of the files here come from other people. They are listed on this page, with their licences.

## KOReader

- `kindle-root/koreader/koreader.sh` is KOReader's launcher for the Kindle, version 2026.07, with changes. `kindle-root/autosetup/KOReader.sh` is the library icon from KOReader's package for the Kindle.
- [KOReader](https://github.com/koreader/koreader) is under the AGPL-3.0. The program itself is not in this project: `tools/prepare.ps1` gets it from the KindleModding package server.

## Fonts (`kindle-root/fonts/`)

All 17 families are under the [SIL Open Font License 1.1](https://openfontlicense.org). The licence of each family, with the names of its makers, is in [`kindle-root/fonts/licenses/`](kindle-root/fonts/licenses).

| Families | What was done to them |
|---|---|
| Alegreya, Andada Pro, Atkinson Hyperlegible, Bitter, Crimson Pro, EB Garamond, Literata, Newsreader, Spectral, Vollkorn | From [Google Fonts](https://github.com/google/fonts). Changed: the variable fonts were cut into four fixed styles, and names and weights were set so that KOReader finds them ([`tools/fonts/build.py`](tools/fonts/build.py)). |
| Charis SIL, Gentium Book Plus, Libre Baskerville, Lora, Merriweather, PT Serif, Source Serif 4 | Not changed. Their licences reserve the name for the original, so these are the makers' own files; only the file names are shorter. `build.py` has the address of each. |

## Dictionaries (`kindle-root/koreader/data/dict/`)

They are the files that [`tools/dicts/fetch.sh`](tools/dicts/fetch.sh) downloads and unpacks. The dictionaries were not changed; the small `.oft` files next to them are look-up tables that KOReader's dictionary program made.

| Dictionary | From | Licence |
|---|---|---|
| Wiktionary English | [Vuizur's Wiktionary dictionaries](https://github.com/Vuizur/Wiktionary-Dictionaries), made from the [English Wiktionary](https://en.wiktionary.org). The authors are Wiktionary's contributors; every entry's page there has its history. | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) and [GFDL](https://www.gnu.org/licenses/fdl-1.3.html), as stated by its maker |
| GCIDE (Webster 1913 and additions) | [KOReader's dictionary downloads](https://github.com/koreader/koreader/wiki/Dictionary-support), made from the [GNU Collaborative International Dictionary of English](https://gcide.gnu.org.ua). Its source text is there and on [ftp.gnu.org](https://ftp.gnu.org/gnu/gcide/). | [GPL-3.0](licenses/GPL-3.0.txt) or later |
| WordNet 1.7 | [dicts-stardict-form-xdxf](https://gitlab.com/avsej/dicts-stardict-form-xdxf), made from Princeton University's [WordNet](https://wordnet.princeton.edu) | [WordNet licence](licenses/WordNet.txt) |

## Not included

- **SpiderCat**, the jailbreak, is by sparklerfish and belongs to [KindleModding](https://kindlemodding.org). `tools/prepare.ps1` downloads it from there.
- The **demo library** in the pictures is made up: titles, authors, covers and texts come from [`tools/demo`](tools/demo).

Kindle is a trademark of Amazon. Kobo is a trademark of Rakuten Kobo. This project belongs to neither, and neither supports it.
