"""Sveglie: (1) compila e lancia tests/alarm_tests.m (logica vera dell'app, GNUstep);
(2) confronta la prossima suoneria dell'app con un calcolo INDIPENDENTE in Python (zoneinfo, Europe/Zurich)
su migliaia di casi, con molti attorno ai cambi d'ora legale. Uso: python3 tests/test_alarms.py"""
import os, random, subprocess, sys
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..")
S = os.path.join(ROOT, "Sveglia", "Sources"); Z = ZoneInfo("Europe/Zurich")
LIBS = "$(gnustep-config --base-libs)"; FLAGS = "-std=gnu99 $(gnustep-config --objc-flags) -Wall"
res = []
def ok(c, n, x=""): print("%s %s %s" % ("PASS" if c else "FAIL", n, x)); res.append(bool(c))

def build(out, main, *srcs):
    cmd = "gcc %s -o %s %s %s %s 2>&1" % (FLAGS, out, os.path.join(HERE, main), " ".join(os.path.join(S, s) for s in srcs), LIBS)
    r = subprocess.run(cmd, shell=True, capture_output=True, text=True)
    bad = [l for l in r.stdout.splitlines() if "error" in l or "warning" in l]
    return not bad, "\n".join(bad)

# (1) scenari Obj-C
good, msg = build("/tmp/alarm_tests", "alarm_tests.m", "SVAlarm.m", "SVAlarmTime.m", "SVAlarmStore.m", "SVAlarmEngine.m", "SVAlarmPlan.m", "SVAlarmVolume.m", "SVAlarmAudioPolicy.m")
ok(good, "alarm_tests.m compila senza avvisi", msg)
r = subprocess.run(["/tmp/alarm_tests"], capture_output=True, text=True)
print(r.stdout.strip())
for line in r.stdout.splitlines():
    if line.startswith(("PASS", "FAIL")): res.append(line.startswith("PASS"))
# NB: le prove Obj-C sono gia' contate qui sopra; sotto il confronto con Python

# (2) riferimento indipendente
good, msg = build("/tmp/alarm_cli", "alarm_cli.m", "SVAlarm.m", "SVAlarmTime.m")
ok(good, "alarm_cli.m compila senza avvisi", msg)

def ref_next(h, m, mask, ref_epoch):
    ref = datetime.fromtimestamp(ref_epoch, timezone.utc)
    d0 = ref.astimezone(Z).date()
    for k in range(0, 9):
        d = d0 + timedelta(days=k)
        if mask and not (mask >> d.weekday()) & 1: continue
        inst = datetime(d.year, d.month, d.day, h, m, tzinfo=Z)      # fold=0: ora doppia = la prima; ora inesistente = scarto di prima
        t = int(inst.timestamp())
        if t > ref_epoch: return t
    return -1

random.seed(20261204)
cases = []
dst = [datetime(2026, 3, 29, 0, 0, tzinfo=timezone.utc), datetime(2026, 10, 25, 0, 0, tzinfo=timezone.utc),
       datetime(2027, 3, 28, 0, 0, tzinfo=timezone.utc), datetime(2027, 10, 31, 0, 0, tzinfo=timezone.utc),
       datetime(2028, 3, 26, 0, 0, tzinfo=timezone.utc), datetime(2028, 10, 29, 0, 0, tzinfo=timezone.utc)]
for _ in range(4000):
    base = random.choice(dst) + timedelta(minutes=random.randint(-3 * 1440, 3 * 1440))
    h = random.choice([0, 1, 2, 2, 2, 3, 3, 5, 6, 12, 23]); m = random.choice([0, 15, 30, 59, random.randint(0, 59)])
    cases.append((h, m, random.choice([0, 127, 1 | 4 | 16, 32 | 64, 1 << random.randint(0, 6), random.randint(0, 127)]), int(base.timestamp())))
for _ in range(3000):
    base = datetime(2026, 1, 1, tzinfo=timezone.utc) + timedelta(minutes=random.randint(0, 3 * 365 * 1440))
    cases.append((random.randint(0, 23), random.randint(0, 59), random.randint(0, 127), int(base.timestamp()) + random.randint(0, 59)))
inp = "\n".join("%d %d %d %d" % c for c in cases) + "\n"
out = subprocess.run(["/tmp/alarm_cli"], input=inp, capture_output=True, text=True).stdout.split()
bad = []
for c, o in zip(cases, out):
    want = ref_next(*c)
    if want != int(o): bad.append((c, want, int(o)))
ok(len(out) == len(cases) and not bad, "prossima suoneria app == zoneinfo su %d casi (%d vicino ai cambi d'ora)" % (len(cases), 4000), str(bad[:3]))

# casi fissi del cambio d'ora, calcolati da Python
def chk(name, h, m, mask, ref, want_local):
    got = int(subprocess.run(["/tmp/alarm_cli"], input="%d %d %d %d\n" % (h, m, mask, int(ref.timestamp())), capture_output=True, text=True).stdout)
    want = int(want_local.timestamp())
    ok(got == want, name, "" if got == want else "app %s atteso %s" % (datetime.fromtimestamp(got, timezone.utc), datetime.fromtimestamp(want, timezone.utc)))
chk("2027-03-28 02:30 inesistente -> 01:30 UTC (03:30 CEST)", 2, 30, 127, datetime(2027, 3, 27, 12, 0, tzinfo=Z), datetime(2027, 3, 28, 1, 30, tzinfo=timezone.utc))
chk("2027-10-31 02:30 doppia -> prima volta (00:30 UTC)", 2, 30, 127, datetime(2027, 10, 30, 12, 0, tzinfo=Z), datetime(2027, 10, 31, 0, 30, tzinfo=timezone.utc))
chk("2027-03-28 06:30 CEST = 04:30 UTC", 6, 30, 127, datetime(2027, 3, 27, 12, 0, tzinfo=Z), datetime(2027, 3, 28, 4, 30, tzinfo=timezone.utc))
chk("2027-10-31 06:30 CET = 05:30 UTC", 6, 30, 127, datetime(2027, 10, 30, 12, 0, tzinfo=Z), datetime(2027, 10, 31, 5, 30, tzinfo=timezone.utc))
print("\n%d/%d prove superate" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
