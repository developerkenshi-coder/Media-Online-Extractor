#!/bin/bash
# Crea "Media Online Extractor.app" per Mac. Serve solo Xcode o i suoi strumenti da riga di comando.
#   mac/crea-app.sh          le due app da distribuire, una per processore: uscita/Apple Silicon e uscita/Intel, con i loro zip
#   mac/crea-app.sh prova    quella di prova per questo Mac, che usa dati e servizi finti: uscita/prova
# Restano separate perché la parte Intel non gira più sui Mac Apple Silicon da macOS 28.
set -euo pipefail
cd "$(dirname "$0")/.."
versione=2.0.0
motore=1.37.1
nome="Media Online Extractor"
lavoro=$(mktemp -d)
trap 'rm -rf "$lavoro"' EXIT

# le traduzioni comuni vengono dal programma per Windows
sh mac/traduzioni.sh > "$lavoro/Comuni.swift"
xcrun swiftc -O -o "$lavoro/icona" mac/prove/icona.swift
"$lavoro/icona" "$lavoro/icona.iconset"
iconutil -c icns "$lavoro/icona.iconset" -o "$lavoro/icona.icns"

# crea <cartella> <architettura> [opzioni e file in più per il compilatore]
crea() {
    local app="$1/$nome.app" a=$2
    xcrun swiftc -O -swift-version 5 -module-name MediaOnlineExtractor -lresolv -lz -target "$a-apple-macos12.0" -o "$lavoro/$a" mac/*.swift "$lavoro/Comuni.swift" "${@:3}"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    mv "$lavoro/$a" "$app/Contents/MacOS/$nome"
    sed "s/VERSIONE/$versione/" mac/Info.plist > "$app/Contents/Info.plist"
    cp "$lavoro/icona.icns" LICENSE LICENZE-TERZE-PARTI.md "$app/Contents/Resources/"
}
firma() {
    xattr -cr "$1"
    codesign --force --sign - "$1" 2> /dev/null
    codesign --verify --strict "$1"
    echo "Creata: $1"
}

if [ "${1:-}" = prova ]; then
    crea uscita/prova "$(uname -m)" -D PROVA mac/prove/giro.swift
    plutil -replace CFBundleIdentifier -string io.github.developerkenshi-coder.media-online-extractor.prova "uscita/prova/$nome.app/Contents/Info.plist"
    firma "uscita/prova/$nome.app"
    exit
fi

# completa <nome della variante> <architettura> <architettura nel nome del motore> <impronta pubblicata del motore>
completa() {
    local f="motore/icloudpd-$motore-macos-$3"
    mkdir -p motore
    [ -f "$f" ] || curl -fsSL -o "$f" "https://github.com/icloud-photos-downloader/icloud_photos_downloader/releases/download/v$motore/$(basename "$f")"
    echo "$4  $f" | shasum -a 256 -c - > /dev/null || { rm -f "$f"; echo "Impronta del motore $1 diversa da quella attesa" >&2; return 1; }
    crea "uscita/$1" "$2"
    install -m 755 "$f" "uscita/$1/$nome.app/Contents/Resources/icloudpd" # ufficiale, senza modifiche
    firma "uscita/$1/$nome.app"
    rm -f "uscita/$nome Mac $1.zip"
    ditto -c -k --keepParent "uscita/$1/$nome.app" "uscita/$nome Mac $1.zip"
}
completa "Apple Silicon" arm64 arm64 5415d80e9764f34866d1842036d148cfd134770890a4498b39e6c3d0c515b379 & uno=$!
completa Intel x86_64 amd64 1846510eb30bf76123070abc89fef72c608616475a1896abaec042f5ecc22e74 & due=$!
wait $uno
wait $due
ls -l uscita/*.zip
