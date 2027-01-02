#!/usr/bin/env python3
"""Finto icloudpd per provare il programma senza account Apple: stesse righe, domande e barra di icloudpd 1.37.1.
Password "giusta" e codice 123456 vengono accettati. Non fa parte del programma distribuito."""
import json, os, sys, time

a = sys.argv[1:]
scenario = os.environ.get("FINTO_SCENARIO", "")

def arg(n, da=a): return da[da.index(n) + 1] if n in da else None
def log(l, t): print(time.strftime("%Y-%m-%d %H:%M:%S"), l.ljust(8), t, flush=True)
def chiedi(t):
    sys.stdout.write(t); sys.stdout.flush()
    return sys.stdin.readline().strip()

with open(os.environ["FINTO_TRACCIA"], "a") as f: f.write("|".join(a) + "\n")
cartella = arg("--cookie-directory")
sessione, utente = cartella + "/prova.session", arg("--username")

def scrivi_sessione():  # come pyicloud: la riscrive a ogni risposta
    with open(sessione, "w") as f: json.dump({"ok": "x" * 200000}, f)

time.sleep(0.2)
if not os.path.exists(sessione):
    sys.stderr.write("GetPassWarning: Can not control echo on the terminal.\nWarning: Password input may be echoed.\niCloud Password for %s:" % utente); sys.stderr.flush()
    p = sys.stdin.readline().strip()
    time.sleep(0.2)
    if p == "bloccata":
        log("ERROR", 'Invalid email/password combination. Apple says: "This Apple Account has been locked for security reasons. Visit iForgot to reset your account (https://iforgot.apple.com)." (-20209)')
        sys.exit(1)
    if p != "giusta":
        log("ERROR", 'Invalid email/password combination. Apple says: "Check the account information you entered and try again." (-20101)')
        sys.exit(1)
    log("INFO", "Two-factor authentication is required (2fa)")
    print("  a: (•••) •••-••12\n  b: (•••) •••-••89", flush=True)
    r = chiedi("Please enter two-factor authentication code or device index (a..b) to send SMS with a code: ")
    if r in "ab": r = chiedi("Please enter two-factor authentication code that you received over SMS: ")
    time.sleep(0.2)
    if r != "123456":
        log("ERROR", "Failed to verify two-factor authentication code")
        sys.exit(1)
    scrivi_sessione()
    log("INFO", "Great, you're all set up. The script can now be run without user interaction until 2FA expires.")
json.load(open(sessione))  # una sessione scritta a metà si vede qui
if scenario.startswith("adp") and not os.path.exists(cartella + "/consenso.session"):
    if "--adp-web-access" not in a: log("ERROR", "Private db access disabled for this account. (ACCESS_DENIED)"); sys.exit(1)
    log("INFO", "Approve the iCloud web access request on your Apple device (waiting 120s)")
    time.sleep(1)
    if scenario == "adpscade": log("ERROR", "Timed out waiting for the iCloud web access approval"); sys.exit(1)
    with open(cartella + "/consenso.session", "w") as f: f.write("{}")
if "--list-libraries" in a: print("SharedSync-1234-ABCD\nPrimarySync"); sys.exit()
if "--list-albums" in a: print("Albums:\nVideos\nFavorites\nRecently Deleted\nVacanze à €"); sys.exit()

blocchi = []
for x in a:
    if x == "--username": blocchi.append([])
    if blocchi: blocchi[-1].append(x)
prova = "--dry-run" in a
for b in blocchi:
    fonte = next((x for x in b if x.startswith(("--album=", "--library="))), None)
    n = (12480 if prova else 240) if fonte is None else 936 if fonte == "--album=Videos" else 20 if fonte.startswith("--album=") else 30
    nome = "IMG" if fonte is None else "ALB" if fonte.startswith("--album=") else "LIB"
    d = arg("--directory", b)
    log("INFO", "Downloading %d original photos and videos to %s ..." % (n, d))
    for i in range(1, n + 1):
        time.sleep(0.01)
        scrivi_sessione()
        if not prova:
            m = d + "/" + time.strftime(arg("--folder-structure").replace("{:", "").replace("}", ""), (2026, 12, 31, 0, 0, 0, 0, 0, 0))
            os.makedirs(m, exist_ok=True)
            f = "%s/%s_%04d.HEIC" % (m, nome, i)
            if scenario == "falliti" and i % 80 == 0: log("ERROR", "Connection lost while downloading %s: reset" % f)
            elif scenario == "pieno" and i == 60: log("ERROR", "IOError while writing file to %s: [Errno 28] No space left on device. Skipping this file..." % f)
            elif not os.path.exists(f):
                with open(f, "w") as u: u.write(utente)
                log("INFO", "Downloaded " + f)
            if scenario == "caduta" and i == 100: log("ERROR", "HTTPSConnectionPool(host='p01'): Max retries exceeded"); sys.exit(1)
        sys.stderr.write("\r%3d%%|%s| %d/%d [00:01<00:02, 90.00it/s]" % (100 * i // n, "█" * (i * 10 // n), i, n)); sys.stderr.flush()
    sys.stderr.write("\n")
    log("INFO", "All photos and videos have been downloaded")
