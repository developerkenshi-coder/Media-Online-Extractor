#!/bin/sh
# Trasforma le traduzioni di src/Testi.cs in un dizionario Swift.
echo "// Generato da mac/traduzioni.sh"
echo "let testiComuni: [String: String] = Dictionary(["
perl -ne 'print "    (\"$1\", \"$2\"),\n" if /^\s*\{\s*"((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)"\s*\},?\s*$/' "$(dirname "$0")/../src/Testi.cs"
echo "] as [(String, String)], uniquingKeysWith: { a, _ in a })"
