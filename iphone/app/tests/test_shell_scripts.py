"""Prova i comandi di INSTALLA.txt e gli script prerm/postrm del pacchetto.
L'"iPhone" e' una cartella finta con SOLO gli strumenti che ci sono davvero (cat, rm, mv, chown,
chmod, ls + dpkg/su/uicache/killall finti): niente wc, tr, head, grep, cut, stat. ssh e' una funzione
che esegue il comando remoto con /bin/sh (dash) e con /bin/bash (su iOS /bin/sh e' bash).
Uso: python3 tests/test_shell_scripts.py   (alcune prove usano sudo per chown 501:501)"""
import os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..")
T = lambda n: open(os.path.join(ROOT, "tools", n)).read().strip()
PHONE_TOOLS = ("cat", "rm", "mv", "chown", "chmod", "ls")
FORBIDDEN = ("wc", "tr", "head", "grep", "cut", "stat", "sed", "awk", "sha256sum", "shasum")
res = []
def ok(cond, name, extra=""):
    print("%s %s %s" % ("PASS" if cond else "FAIL", name, extra)); res.append(bool(cond))

def setup():
    d = tempfile.mkdtemp(); ph = os.path.join(d, "phone")
    for sub in ("tmp", "prefs", "Applications"): os.makedirs(os.path.join(ph, sub))
    for sub in ("bin", "home"): os.makedirs(os.path.join(d, sub))
    b = os.path.join(d, "bin"); log = os.path.join(d, "log")
    fakes = {
        "dpkg": r'''echo "dpkg $*" >> %(log)s
case "$1" in
  -i) [ -n "$FAKE_DPKG_RC" ] && [ "$FAKE_DPKG_RC" != 0 ] && exit $FAKE_DPKG_RC; : > %(ph)s/installed; /bin/mkdir -p %(ph)s/Applications/Sveglia.app;;
  -r) rm -f %(ph)s/installed; /bin/rm -rf %(ph)s/Applications/Sveglia.app;;
  -s) if [ -e %(ph)s/installed ]; then echo "Package: ch.isan.sveglia"; echo "Status: install ok installed"; echo "Version: 1.1.1"; else echo "dpkg-query: package 'ch.isan.sveglia' is not installed and no information is available" >&2; exit 1; fi;;
esac
exit ${FAKE_DPKG_RC:-0}''' % {"log": log, "ph": ph},
        "su": 'echo "su $*" >> %s; exit ${FAKE_SU_RC:-0}' % log,
        "uicache": 'echo uicache >> %s' % log,
        "killall": 'echo "killall $*" >> %s; exit 0' % log,
    }
    for n, body in fakes.items():
        p = os.path.join(b, n); open(p, "w").write("#!/bin/sh\n" + body + "\n"); os.chmod(p, 0o755)
    for tool in PHONE_TOOLS:
        os.symlink(shutil.which(tool), os.path.join(b, tool))
    os.chmod(d, 0o755)
    return d, ph, log

def run_vm(cmd, d, ph, shell="/bin/sh", env_extra=None, input_=None, root=False):
    fake_ssh = ('ssh() { shift; c=$(printf "%%s" "$1" | sed -e "s#/tmp/sveglia.deb#%s/tmp/sveglia.deb#g" '
                '-e "s#/var/mobile/Library/Preferences#%s/prefs#g" -e "s#/Applications/Sveglia.app#%s/Applications/Sveglia.app#g" '
                '-e "s#/usr/bin/uicache#uicache#g"); %s env PATH="%s" FAKE_DPKG_RC="$FAKE_DPKG_RC" FAKE_SU_RC="$FAKE_SU_RC" %s -c "$c"; }; ') % (
                ph, ph, ph, "sudo -n" if root else "", os.path.join(d, "bin"), shell)
    env = dict(os.environ, HOME=os.path.join(d, "home"), FAKE_DPKG_RC="", FAKE_SU_RC=""); env.update(env_extra or {})
    return subprocess.run(["bash", "-c", fake_ssh + cmd], capture_output=True, text=True, env=env, input=input_)

# 0) nessun comando lato iPhone usa strumenti che li' non ci sono
for n in ("oneliner_install.txt", "oneliner_rollback.txt", "oneliner_integrity.txt", "oneliner_install_check.txt",
          "oneliner_rollback_check.txt", "oneliner_token_diag.txt", "vm_token_oneliner.txt",
          "oneliner_sound_check.txt", "oneliner_respring.txt"):
    remote = " ".join(re.findall(r"ssh iphone5 '([^']*)'", T(n)))
    bad = [t for t in FORBIDDEN if re.search(r"(^|[\s;|&(])%s(\s|$)" % t, remote)]
    ok(not bad, "parte iPhone di %-28s senza wc/tr/head/grep/cut/stat" % n, str(bad) if bad else "")
for n in ("prerm", "postrm"):
    body = open(os.path.join(ROOT, "Sveglia", "layout", "DEBIAN", n)).read()
    bad = [t for t in FORBIDDEN if re.search(r"(^|[\s;|&(])%s(\s|$)" % t, body)]
    ok(not bad, "%s senza strumenti mancanti" % n, str(bad) if bad else "")

deb = os.path.join(ROOT, "sveglia.deb")
for shell in ("/bin/sh", "/bin/bash"):
    sh = os.path.basename(shell)
    # integrita' (rilettura dalla VM)
    d, ph, log = setup()
    shutil.copy(deb, os.path.join(d, "home", "sveglia.deb")); shutil.copy(deb, os.path.join(ph, "tmp", "sveglia.deb"))
    r = run_vm(T("oneliner_integrity.txt"), d, ph, shell); ok(r.stdout.strip() == "INTEGRO", "[%s] integrita' file giusto" % sh, repr(r.stdout.strip()))
    with open(os.path.join(ph, "tmp", "sveglia.deb"), "r+b") as f: f.seek(1000); f.write(b"X")
    r = run_vm(T("oneliner_integrity.txt"), d, ph, shell); ok("ROTTO" in r.stdout, "[%s] integrita' 1 byte cambiato (stessa dimensione) -> ROTTO" % sh)
    os.remove(os.path.join(ph, "tmp", "sveglia.deb"))
    r = run_vm(T("oneliner_integrity.txt"), d, ph, shell); ok("ROTTO" in r.stdout, "[%s] integrita' file mancante -> ROTTO" % sh)
    # installazione
    for dpkg_rc, su_rc, want_rc, name in ((0, 0, 0, "tutto ok"), (0, 1, 1, "uicache fallisce"), (2, 0, 2, "dpkg fallisce")):
        d, ph, log = setup(); shutil.copy(deb, os.path.join(ph, "tmp", "sveglia.deb"))
        r = run_vm(T("oneliner_install.txt"), d, ph, shell, env_extra={"FAKE_DPKG_RC": str(dpkg_rc), "FAKE_SU_RC": str(su_rc)})
        calls = open(log).read() if os.path.exists(log) else ""
        gone = not os.path.exists(os.path.join(ph, "tmp", "sveglia.deb"))
        ok(r.returncode == want_rc and gone and (("su " in calls) == (dpkg_rc == 0)),
           "[%s] installazione, %s: exit=%d, .deb cancellato=%s" % (sh, name, r.returncode, gone))
        if name == "tutto ok":
            c = run_vm(T("oneliner_install_check.txt"), d, ph, shell).stdout
            ok("Status: install ok installed" in c and "Version: 1.1.1" in c and "Sveglia.app" in c and "No such" not in c and "cannot" not in c, "[%s] controllo installazione" % sh, repr(c.strip()))
    # token (parte remota come root: chown 501:501)
    d, ph, log = setup(); subprocess.check_call(["sudo", "-n", "chown", "501:501", os.path.join(ph, "prefs")])
    r = run_vm(T("vm_token_oneliner.txt"), d, ph, shell, input_="hl_FintoTokenDiProva1234567890abcdefghijklmn\n", root=True)
    f = os.path.join(ph, "prefs", "ch.isan.sveglia.token"); st = os.stat(f)
    ok("OK" in r.stdout and st.st_uid == 501 and (st.st_mode & 0o777) == 0o600 and "hl_Finto" not in r.stdout + r.stderr,
       "[%s] import token con soli strumenti iPhone (501, 600, token mai stampato)" % sh)
    r = run_vm(T("oneliner_token_diag.txt"), d, ph, shell)
    ok("ch.isan.sveglia.token" in r.stdout and "-rw-------" in r.stdout, "[%s] diagnosi token: mostra il file 0600" % sh)
    subprocess.run(["sudo", "-n", "rm", "-rf", d])
    # rollback + controllo
    d, ph, log = setup(); shutil.copy(deb, os.path.join(ph, "tmp", "sveglia.deb"))
    run_vm(T("oneliner_install.txt"), d, ph, shell)
    for fn in ("ch.isan.sveglia.plist", "ch.isan.sveglia.token", "ch.isan.sveglia.token.tmp", "com.apple.altro.plist"):
        open(os.path.join(ph, "prefs", fn), "w").write("x")
    r0 = run_vm(T("oneliner_rollback_check.txt"), d, ph, shell).stdout.strip()
    r = run_vm(T("oneliner_rollback.txt"), d, ph, shell)
    left = sorted(os.listdir(os.path.join(ph, "prefs"))); calls = open(log).read()
    ok(r.returncode == 0 and left == ["com.apple.altro.plist"] and "killall cfprefsd" in calls, "[%s] rollback: file Sveglia via, altre preferenze intatte" % sh, str(left))
    r1 = run_vm(T("oneliner_rollback_check.txt"), d, ph, shell).stdout.strip()
    ok(r0 == "0" and r1 == "4", "[%s] controllo rollback: prima %s, dopo %s (4 = pulito)" % (sh, r0, r1))
    os.remove(os.path.join(d, "bin", "killall"))
    r = run_vm(T("oneliner_rollback.txt"), d, ph, shell)
    ok(r.returncode == 0 or r.returncode == 1, "[%s] rollback con killall assente: non si blocca" % sh, "exit=%d" % r.returncode)

# prerm / postrm dal .deb
ex = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-e", deb, ex])
for n in ("prerm", "postrm"):
    same = open(os.path.join(ex, n)).read() == open(os.path.join(ROOT, "Sveglia", "layout", "DEBIAN", n)).read()
    ok(same and os.stat(os.path.join(ex, n)).st_mode & 0o111, "%s nel .deb uguale ai sorgenti ed eseguibile" % n)
for killall in (True, False):
    for arg, deletes in (("remove", True), ("purge", True), ("upgrade", False), ("failed-upgrade", False),
                         ("abort-install", False), ("abort-upgrade", False), ("disappear", False)):
        d, ph, log = setup()
        if not killall: os.remove(os.path.join(d, "bin", "killall"))
        for fn in ("ch.isan.sveglia.plist", "ch.isan.sveglia.token", "ch.isan.sveglia.token.tmp", "com.apple.altro.plist"):
            open(os.path.join(ph, "prefs", fn), "w").write("x")
        s = open(os.path.join(ex, "postrm")).read().replace("/var/mobile/Library/Preferences", os.path.join(ph, "prefs"))
        p = os.path.join(d, "postrm"); open(p, "w").write(s)
        r = subprocess.run(["/bin/sh", p, arg, "1.1.1"], capture_output=True, text=True, env={"PATH": os.path.join(d, "bin")})
        left = sorted(os.listdir(os.path.join(ph, "prefs"))); calls = open(log).read() if os.path.exists(log) else ""
        good = r.returncode == 0 and (left == ["com.apple.altro.plist"] if deletes else len(left) == 4) \
               and (("killall cfprefsd" in calls) == (deletes and killall)) and not r.stderr
        ok(good, "postrm %-15s %-13s -> %s" % (arg, "" if killall else "(no killall)",
           "cancella token/preferenze" if deletes else "il token resta"), r.stderr.strip())
for arg, kills in (("remove", True), ("upgrade", False)):
    d, ph, log = setup()
    r = subprocess.run(["/bin/sh", os.path.join(ex, "prerm"), arg], env={"PATH": os.path.join(d, "bin")})
    calls = open(log).read() if os.path.exists(log) else ""
    ok(r.returncode == 0 and (("killall Sveglia" in calls) == kills), "prerm %-8s -> %s" % (arg, "chiude l'app" if kills else "niente"))
print("\n%d/%d prove superate" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
