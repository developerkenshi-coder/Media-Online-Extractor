"""Crea uno zip di prova: crea-zip.py <file> [zip64] con {"nome": "contenuto in base64"} sullo standard input."""
import base64, json, os, struct, sys, zipfile

file = sys.argv[1]
with zipfile.ZipFile(file + ".tmp", "w", zipfile.ZIP_DEFLATED) as z:
    for n, v in json.load(sys.stdin).items(): z.writestr(n, base64.b64decode(v))
if "zip64" in sys.argv:
    # riscrive l'indice come fa Google oltre i 4 GB: valori in zip64 e, in più, il numero del disco (28 byte)
    b = open(file + ".tmp", "rb").read()
    f = len(b) - 22
    quante, p = struct.unpack_from("<H", b, f + 10)[0], struct.unpack_from("<I", b, f + 16)[0]
    inizio, r, pieno = p, b[:p], 0xFFFFFFFF
    for _ in range(quante):
        compresso, lungo, l, e = struct.unpack_from("<IIHH", b, p + 20)
        dove = struct.unpack_from("<I", b, p + 42)[0]
        r += b[p:p + 20] + struct.pack("<IIHH", pieno, pieno, l, 32) + b[p + 32:p + 42] + struct.pack("<I", pieno) + b[p + 46:p + 46 + l] + struct.pack("<HHQQQI", 1, 28, lungo, compresso, dove, 0)
        p += 46 + l + e
    fine = len(r)
    r += struct.pack("<IQHHIIQQQQ", 0x06064b50, 44, 45, 45, 0, 0, quante, quante, fine - inizio, inizio) + struct.pack("<IIQI", 0x07064b50, 0, fine, 1) + struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 0xFFFF, 0xFFFF, pieno, pieno, 0)
    open(file + ".tmp", "wb").write(r)
os.rename(file + ".tmp", file)
