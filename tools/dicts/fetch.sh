#!/bin/sh
# Downloads the three English dictionaries Hush ships with, checks them, and unpacks them into
# kindle-root/koreader/data/dict/ (copy that folder to koreader/data/dict on the Kindle).
# The checksums are of the files downloaded on 2026-12-12; if a source has since changed its file,
# the check fails and nothing is unpacked: check the new file yourself and update the sum.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT="$HERE/../../kindle-root/koreader/data/dict"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

get() { # name url sha256
    echo "Downloading $1"
    curl -fL --retry 2 -o "$TMP/a.tar.gz" "$2"
    echo "$3  $TMP/a.tar.gz" | sha256sum -c - >/dev/null || { echo "Checksum mismatch for $1; skipped"; return 0; }
    # Refuse archives with absolute paths or ..
    if tar -tzf "$TMP/a.tar.gz" | grep -qE '(^/|(^|/)\.\.(/|$))'; then echo "Unsafe paths in $1; skipped"; return 0; fi
    rm -rf "$TMP/x"; mkdir "$TMP/x"; tar -xzf "$TMP/a.tar.gz" -C "$TMP/x" --no-same-owner
    ifo=$(find "$TMP/x" -name '*.ifo' | head -1)
    rm -rf "$OUT/$1"; mkdir -p "$OUT/$1"
    cp "$(dirname "$ifo")"/* "$OUT/$1/"
    echo "  -> $OUT/$1"
}

get "Wiktionary English" "https://github.com/Vuizur/Wiktionary-Dictionaries/raw/master/English-English%20Wiktionary%20dictionary%20stardict.tar.gz" 2800f630d2975ea29a7b5763e7d79ed71dab9abcc6157534d75c7cd721e8b64b
get "WordNet" "https://gitlab.com/avsej/dicts-stardict-form-xdxf/raw/d636cc5e8d4a47e22ac7466f4af6d435a8a3f650/001/stardict-comn_dictd03_wn-2.4.2.tar.gz" f7570f98c18214d73210f67aba9b3daa1555ef74a10c02b42c2286a24292140c
get "GCIDE Webster" "http://build.koreader.rocks/download/dict/gcide.tar.gz" be3c1293e3ebcd9bfbfea24b0a73381def27be665dec4c23c03896d4b42ab7f1
