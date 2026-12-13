"""Prova l'importazione del token (SVTokenImport.m, lo stesso file dell'app, compilato con GNUstep)
e il comando su una riga della VM (parte remota eseguita qui con sh, come root, in una cartella finta).
Uso: python3 tests/test_token_import.py   (token finti, nessun segreto)"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CLI = "/tmp/import_cli"
subprocess.check_call("gcc -std=gnu99 $(gnustep-config --objc-flags) -o %s %s/import_cli.m "
                      "%s/../Sveglia/Sources/SVTokenImport.m $(gnustep-config --base-libs) 2>/dev/null"
                      % (CLI, HERE, HERE), shell=True)
FAKE = "hl_" + "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_xyz12"   # 46 caratteri come quelli veri
D = tempfile.mkdtemp()
F = os.path.join(D, "ch.isan.sveglia.token")
res = []

def run(want=None, user=None):
    cmd = [CLI, F] + ([want] if want else [])
    if user:
        cmd = ["sudo", "-n", "setpriv", "--reuid=%d" % user, "--regid=%d" % user, "--clear-groups", "env", "HOME=/tmp/gs501"] + cmd
    return json.loads(subprocess.check_output(cmd, stderr=subprocess.DEVNULL))

def case(name, r, esito, salvato, uguale=None, rimasto=False):
    ok = r["esito"] == esito and r["salvato"] == salvato and r["file_rimasto"] == rimasto \
         and (uguale is None or r["uguale"] == uguale)
    print("%s %-44s esito=%d salvato=%s file_rimasto=%s  %s" % ("PASS" if ok else "FAIL", name, r["esito"],
          r["salvato"], r["file_rimasto"], r["msg"].replace("\n", " / ")))
    res.append(ok)

def write(data, mode=0o600):
    if os.path.lexists(F):
        if os.path.isdir(F) and not os.path.islink(F): shutil.rmtree(F)
        else: os.remove(F)
    with open(F, "wb") as f: f.write(data)
    os.chmod(F, mode)

case("file assente", run(), 0, False)
write((FAKE + "\n").encode());              case("token + a capo -> importato, file cancellato", run(FAKE), 1, True, True)
write(("  \t" + FAKE + " \r\n\n").encode()); case("spazi/tab/CRLF tolti", run(FAKE), 1, True, True)
write(FAKE.encode());                       case("token senza a capo", run(FAKE), 1, True, True)
write(b"");                                 case("file vuoto", run(), 3, False)
write(b" \n\t\n");                          case("solo spazi", run(), 3, False)
write(b"hl_abc def ghi jkl");               case("spazio dentro il token -> non valido", run(), 4, False)
write(b"hl_x");                             case("troppo corto -> non valido", run(), 4, False)
write(b"A" * 300);                          case("troppo lungo -> non valido", run(), 4, False)
write(b"x" * 5000);                         case("file > 4096 byte -> non valido", run(), 4, False)
write(b"\xff\xfe\x00bad");                  case("non UTF-8 -> non valido", run(), 4, False)
os.mkdir(F);                                case("cartella al posto del file -> non valido, non toccata", run(), 4, False, rimasto=True)
if os.path.isdir(F): os.rmdir(F)
tgt = os.path.join(D, "altro"); open(tgt, "w").write(FAKE); os.symlink(tgt, F)
r = run(); case("link simbolico -> non valido, non seguito", r, 4, False)
print("     (file puntato dal link ancora presente: %s)" % os.path.exists(tgt)); res.append(os.path.exists(tgt))
write(FAKE.encode(), 0o000)
if os.geteuid() != 0: case("file non leggibile", run(), 5, False, rimasto=True)
os.chmod(F, 0o600)
write(FAKE.encode()); os.chmod(D, 0o555)    # cartella senza scrittura: non si cancella
case("cancellazione impossibile -> salvato, avviso", run(FAKE), 2, True, True, rimasto=True)
os.chmod(D, 0o755); os.remove(F)

# --- comando della VM: la parte remota, identica a INSTALLA.txt, con il percorso sostituito ----------
remote = open(os.path.join(HERE, "..", "tools", "remote_token_cmd.txt")).read().strip()
remote_test = remote.replace("/var/mobile/Library/Preferences", D)
assert remote_test != remote
subprocess.check_call(["sudo", "-n", "chown", "501:501", D])              # come /var/mobile/Library/Preferences
p = subprocess.run(["sudo", "-n", "sh", "-c", remote_test], input=FAKE.encode(), capture_output=True)
st = os.stat(F)
ok = p.returncode == 0 and p.stdout.strip() == b"OK" and st.st_uid == 501 and st.st_gid == 501 \
     and (st.st_mode & 0o777) == 0o600 and not os.path.exists(F + ".tmp")
print("%s parte remota (root, umask 077, 501:501, 600, mv) uid=%d gid=%d mode=%o out=%r"
      % ("PASS" if ok else "FAIL", st.st_uid, st.st_gid, st.st_mode & 0o777, p.stdout.strip()))
res.append(ok)
# l'app gira come mobile (uid 501): legge, salva e cancella il file
case("app come uid 501 legge e cancella il file", run(FAKE, user=501), 1, True, True)
# vuoto inviato per errore: il comando locale non manda nulla se T e' vuoto
local = open(os.path.join(HERE, "..", "tools", "vm_token_oneliner.txt")).read().strip()
fake_ssh = "ssh() { shift; sudo -n sh -c \"$(printf '%s' \"$1\" | sed 's#/var/mobile/Library/Preferences#" + D + "#g')\"; }; "
for name, inp, want in (("comando VM completo, token digitato", FAKE + "\n", "OK"), ("comando VM, invio a vuoto", "\n", "")):
    q = subprocess.run(["bash", "-c", fake_ssh + local], input=inp.encode(), capture_output=True)
    out = q.stdout.decode().strip()
    ok = (want in out if want else ("OK" not in out and not os.path.exists(F))) and FAKE not in q.stdout.decode() + q.stderr.decode()
    print("%s %-44s exit=%d out=%r (token mai stampato: %s)" % ("PASS" if ok else "FAIL", name, q.returncode, out,
          FAKE not in q.stdout.decode() + q.stderr.decode()))
    res.append(ok)
    if want: case("  ...e l'app (uid 501) lo importa", run(FAKE, user=501), 1, True, True)
subprocess.run(["sudo", "-n", "rm", "-rf", D])
print("\n%d/%d prove superate" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
