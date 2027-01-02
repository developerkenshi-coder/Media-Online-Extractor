#!/bin/bash
# Prove del programma per Mac, con motore, telefoni e servizi finti: non toccano dati, foto, Download o Cestino veri.
#   mac/prova.sh [varie flusso scenari periodico insieme opzioni ricorda google telefono]
set -euo pipefail
cd "$(dirname "$0")/.."
lavoro=$(cd "$(mktemp -d)" && pwd -P)
pid=()
# le chiavi di prova hanno nel nome la cartella temporanea
pulisci() {
    for d in "$lavoro"/*/dati; do security delete-generic-password -s "Media Online Extractor Prova $d" > /dev/null 2>&1 || true; done
    rm -rf "$lavoro"
}
trap pulisci EXIT

# ogni testo deve avere la sua traduzione
sh mac/traduzioni.sh > "$lavoro/Comuni.swift"
perl -CSD -Mutf8 -e '
    my %note;
    for my $f ("$ARGV[0]", "mac/Testi.swift") { open my $h, "<", $f; while (<$h>) { $note{$1} = 1 if /^\s*\(?"((?:[^"\\]|\\.)+)"[,:] "/ } }
    my $male = 0;
    for my $f (glob "mac/*.swift") { open my $h, "<", $f; while (<$h>) { while (/\bT\("((?:[^"\\]|\\.)*)"\)/g) { unless ($note{$1}) { print "senza traduzione, $f:$.: $1\n"; $male = 1 } } } }
    exit $male' "$lavoro/Comuni.swift"

xcrun swiftc -Onone -swift-version 5 -module-name MediaOnlineExtractor -D PROVA -lresolv -lz -target "$(uname -m)-apple-macos12.0" \
    -o "$lavoro/prova" $(ls mac/*.swift | grep -v mac/main.swift) mac/prove/main.swift "$lavoro/Comuni.swift"

# ogni gruppo ha le sue cartelle, quindi girano tutti insieme
una() {
    local l="$lavoro/$1"
    mkdir -p "$l"/{download,cestino,cavo,immagini,lavoro}
    cp mac/prove/motore-finto.py "$l/motore"
    [ "$1" != flusso ] || xattr -w com.apple.quarantine "0081;00000000;Safari;" "$l/motore" # come nell'app scaricata da Internet
    FINTO_DATI="$l/dati" FINTO_DOWNLOAD="$l/download" FINTO_CESTINO="$l/cestino" FINTO_TELEFONO="$l/cavo" FINTO_IMMAGINI="$l/immagini" FINTO_LAVORO="$l/lavoro" \
        FINTO_TRACCIA="$l/traccia" FINTO_MOTORE="$l/motore" FINTO_ZIP="$PWD/mac/prove/crea-zip.py" FINTO_ATTESA=1 FINTO_SPAZIO=900000000000 "$lavoro/prova" "$1" > "$l/esito" 2>&1
}
[ $# -gt 0 ] || set -- varie flusso scenari periodico insieme opzioni ricorda google telefono
for g in "$@"; do una "$g" & pid+=($!); done
male=0
for i in "${!pid[@]}"; do wait "${pid[$i]}" || male=1; cat "$lavoro/${@:$((i + 1)):1}/esito"; done
exit $male
