"""Controlli statici sui sorgenti e sui pacchetti (Revisan 1.0.3, etichetta versione 1.0.4, sveglie 1.0.5, volume sveglia 1.0.6, audio in secondo piano 1.0.7, mattino e suoni per dormire 1.1).
Uso: python3 tests/test_static.py"""
import os, plistlib, re, subprocess, sys, tempfile
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
res = []
def ok(c, n, x=""): print("%s %s %s" % ("PASS" if c else "FAIL", n, x)); res.append(bool(c))
src = open(os.path.join(ROOT, "Sveglia/Sources/SVHubClient.m")).read()
ok("cfg.allowsCellularAccess = NO;" in src, "sessione: allowsCellularAccess = NO")
ok("sessionWithConfiguration:cfg delegate:self" in src, "sessione con delegate (per i redirect)")
m = re.search(r"willPerformHTTPRedirection:.*?\{(.*?)\n\}", src, re.S)
ok(m and m.group(1).strip() == "completionHandler(nil);", "redirect: willPerformHTTPRedirection chiama solo completionHandler(nil)")
ok(src.index("requestURLForHub:hub path:path") < src.index('@"Bearer "'), "whitelist controllata PRIMA di aggiungere il Bearer")
ok(src.count('@"Bearer "') == 1, "il Bearer viene aggiunto in un solo punto")
sv = open(os.path.join(ROOT, "Sveglia/Sources/SVSettingsViewController.m")).read()
ok(sv.index("canonicalAllowed:_hub.text]) { [self showHubError]; return; }   // niente salvato") < sv.index("[SVSettings setToken:tok]"),
   "impostazioni: indirizzo rifiutato -> niente salvato")
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), d])
    info = plistlib.load(open(os.path.join(d, "Applications/Sveglia.app/Info.plist"), "rb"))
    ats = info.get("NSAppTransportSecurity")
    ok(ats == {"NSAllowsArbitraryLoads": True}, "%s: ATS = solo NSAllowsArbitraryLoads (niente LocalNetworking/ExceptionDomains)" % deb, str(ats))
    ok(info["CFBundleShortVersionString"] == "1.1.3" and info["CFBundleVersion"] == "12", "%s: versione 1.1.3 (12)" % deb)
# 1.0.4: etichetta di versione nelle impostazioni, letta a runtime
vs = open(os.path.join(ROOT, "Sveglia/Sources/SVVersion.m")).read()
ok('[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]' in vs, "SVVersion legge CFBundleShortVersionString dal bundle a runtime")
code = ""
for fn in sorted(os.listdir(os.path.join(ROOT, "Sveglia/Sources"))):
    if fn.endswith((".m", ".h", ".c")):
        code += re.sub(r"//[^\n]*|/\*.*?\*/", "", open(os.path.join(ROOT, "Sveglia/Sources", fn)).read(), flags=re.S)
hits = re.findall(r'@"v?\d+\.\d+(?:\.\d+)?"', code)   # stringhe tipo @"1.0.4" / @"v1.0.4" (gli IP hanno 4 parti)
ok(not hits, "nessuna stringa di versione scritta nel codice (commenti esclusi)", str(hits))
ok("_version = [self label:[SVVersion currentLabel]" in sv, "impostazioni: l'etichetta usa [SVVersion currentLabel]")
m = re.search(r"_version\.frame = CGRectMake\(rx, y \+ 8, cw, 16\)", sv)
ok(m and "y = 46;" in sv and sv.index("_version.frame") < sv.index("y = 46;"),
   "etichetta sulla riga del titolo (y 20-36), colonna destra libera fino a y=46: nessuna sovrapposizione")
d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, "sveglia.deb"), d])
subprocess.check_call("gcc -std=gnu99 $(gnustep-config --objc-flags) -o /tmp/version_cli %s/tests/version_cli.m %s/Sveglia/Sources/SVVersion.m $(gnustep-config --base-libs) 2>/dev/null" % (ROOT, ROOT), shell=True)
plist = os.path.join(d, "Applications/Sveglia.app/Info.plist"); xml = os.path.join(d, "Info.xml")
open(xml, "wb").write(plistlib.dumps(plistlib.load(open(plist, "rb"))))   # GNUstep legge l'XML
r = subprocess.run(["/tmp/version_cli", xml], capture_output=True, text=True); print(r.stdout.strip())
for line in r.stdout.splitlines():
    if line.startswith(("PASS", "FAIL")): res.append(line.startswith("PASS"))

# ---------------- 1.0.5: sveglie ----------------
import glob, wave
SRC = os.path.join(ROOT, "Sveglia/Sources")
def rd(n): return open(os.path.join(SRC, n)).read()
def nocomment(t): return re.sub(r"//[^\n]*|/\*.*?\*/", "", t, flags=re.S)
player, center = nocomment(rd("SVAlarmPlayer.m")), nocomment(rd("SVAlarmCenter.m"))
ok("AVAudioSessionCategoryPlayback" in nocomment(rd("SVKeepAlive.m")) and "setCategory:AVAudioSessionCategoryPlayback" in nocomment(rd("SVKeepAlive.m")), "audio: categoria Playback (suona anche col silenzioso), impostata da SVKeepAlive")
ok(not re.search(r"AVAudioSessionCategory(Ambient|SoloAmbient|PlayAndRecord|Record)", player + nocomment(rd("SVKeepAlive.m"))), "audio: nessun'altra categoria")
alarm_files = [f for f in os.listdir(SRC) if re.match(r"SV(Alarm|Ring|KeepAlive)", f)]
ok(len(alarm_files) >= 20, "file del codice sveglia trovati: %d" % len(alarm_files))
net = re.compile(r"NSURL(Session|Connection|Request)|CFNetwork|CFStream|NSStream|SVHub|SVSettings|\bsocket\s*\(|getaddrinfo|dataWithContentsOfURL|https?://")
hits = {f: net.findall(nocomment(rd(f))) for f in alarm_files}
ok(not any(hits.values()), "codice sveglie: nessun accesso alla rete (niente NSURL*, CFNetwork, stream, socket, http, SVHub)", str({k: v for k, v in hits.items() if v}))
ok("willPresentNotification" in center and re.search(r"willPresentNotification.*?completionHandler\(UNNotificationPresentationOptionNone\)", center, re.S), "notifiche: in primo piano willPresent -> Options None (niente doppio squillo)")
m_start = re.search(r"- \(void\)start \{(.*?)\n\}", center, re.S)
ok(m_start and m_start.group(1).index("delegate = self") < m_start.group(1).index("[self alarmsChanged]"), "notifiche: delegato impostato in start, prima della riprogrammazione")
ok(center.index("removeAllPendingNotificationRequests") < center.index("addNotificationRequest"), "notifiche: si cancella tutto e poi si riprogramma (nessun residuo)")
ok("UNNotificationSound soundNamed:[p objectForKey:SVP_SOUND]" in center, "notifiche: stesso file audio dell'app (SVP_SOUND)")
ok("UNTimeIntervalNotificationTrigger" in center and "SVP_SNOOZE" in center, "notifiche: anche il Posticipa programma una notifica")
ed, lst, clk, app = rd("SVAlarmEditorViewController.m"), rd("SVAlarmListViewController.m"), rd("SVClockViewController.m"), rd("SVAppDelegate.m")
ok(ed.count("[c alarmsChanged]") >= 2 and "requestAuthorizationIfNeeded" in ed, "modifica: salva ed elimina riprogrammano; permesso chiesto al primo salvataggio")
ok("[c alarmsChanged]" in lst and "requestAuthorizationIfNeeded" in lst, "elenco: l'interruttore riprogramma e chiede il permesso")
ok(clk.count("[[SVAlarmCenter shared] alarmsChanged]") >= 1 and clk.count("[[SVAlarmCenter shared] ringEnded]") == 2 and "- (void)ringEnded {" in rd("SVAlarmCenter.m") and re.search(r"- \(void\)ringEnded \{.*?\[self alarmsChanged\]", rd("SVAlarmCenter.m"), re.S), "orologio: Stop e Posticipa (ringEnded -> alarmsChanged) e ritorno in primo piano riprogrammano")
ok("[[SVAlarmCenter shared] start]" in app and app.index("[[SVAlarmCenter shared] start]") < app.index("makeKeyAndVisible"), "avvio: SVAlarmCenter start prima di mostrare la finestra")
ok("requestAuthorizationIfNeeded" not in app and "requestAuthorization" not in nocomment(rd("SVClockViewController.m")), "il permesso NON si chiede al lancio")
ok("BOOL awake = _ring != nil ||" in clk and "applyNight:[SVSettings eNotteAdesso:[NSDate date]] awake:YES" in clk, "suoneria: l'attenuazione notturna si toglie")
ok("_nextAlarm.alpha = dim ? 0.5 : 1" in clk and "bringSubviewToFront:_nextAlarm" in clk, "riga prossima sveglia: sopra il velo, attenuata di notte")
ok("startAlarmSound" in clk and "numberOfLoops = loops" in player and "playIndex:index loops:-1" in player, "suoneria: ripetizione infinita fino a Stop/Posticipa")
ok(re.search(r"define SV_SNOOZE_SECONDS\s+540\b", rd("SVAlarm.h")), "Posticipa = 540 s (9 minuti)")
# disposizione (punti, 568 x 320)
W = 568; hub_w = W / 2; label_x = W / 2 + 8; label_r = W - 24 - 34 - 40 - 6; gear_l = W - 24 - 34 - 40   # 1.1: la luna sta a sinistra dell'ingranaggio
ok(label_r < gear_l and label_x >= 292 - 1, "riga sveglia: x %d..%d, prima della luna (x %d)" % (label_x, label_r, gear_l))
ok("CGRectMake(nax, 16, W - m - 34 - 40 - 6 - nax, 20)" in clk and "_moon.frame = CGRectMake(W - m - 34 - 40, 10, 36, 32)" in clk and "CGRectMake(m, 16, W / 2, 20)" in clk, "riga sveglia: stessa fascia del pallino (y 16-36), frame come da codice")
from PIL import ImageFont
INTER = "/usr/share/fonts/truetype/sand-box/google/Inter/Inter-VariableFont_opsz,wght.ttf"
f13 = ImageFont.truetype(INTER, 13)
widest = max(f13.getlength(t) for t in ("Sveglia: domani 06:30", "Sveglia: mer 06:30", "Posticipata: 06:39", "Nessuna sveglia"))
hubs = re.findall(r'@"\\u25CF[^"]*"', clk)
hub_max = max(f13.getlength(h[1:-1].replace("\\u25CF", "\u25CF").replace("\\u00e8", "\u00e8")) for h in hubs)
ok(widest <= label_r - label_x and 24 + hub_max <= label_x - 4, "riga sveglia: testo piu' largo %.0f pt in %.0f pt; testo piu' largo del pallino finisce a x=%.0f < %.0f" % (widest, label_r - label_x, 24 + hub_max, label_x))
# suoni
names = re.findall(r'@"(sveglia_\w+\.wav)"', rd("SVAlarm.m"))
ok(len(names) == 6 and len(set(names)) == 6, "6 suoni distinti nel codice: %s" % ", ".join(names))
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), d])
    app_dir = os.path.join(d, "Applications/Sveglia.app")
    good = True; info_s = []
    for n in names:
        path = os.path.join(app_dir, n)
        if not os.path.exists(path): good = False; info_s.append(n + " MANCA"); continue
        w = wave.open(path); dur = w.getnframes() / w.getframerate()
        pcm = w.getcomptype() == "NONE" and w.getsampwidth() == 2 and w.getnchannels() == 1
        good = good and pcm and 0 < dur <= 30 and os.path.getsize(path) < 1000000
        info_s.append("%s %.0fs %dkB" % (n[8:-4], dur, os.path.getsize(path) // 1000))
    ok(good, "%s: 6 suoni nel pacchetto, WAV PCM 16 bit mono, durata <= 30 s: %s" % (deb, ", ".join(info_s)))
    extra = [f for f in os.listdir(app_dir) if f.endswith((".caf", ".aif", ".aiff", ".m4a", ".mp3", ".wav")) and f not in names and f != "sveglia_silenzio.wav"]
    ok(not extra, "%s: nessun altro file audio" % deb, str(extra))
    info = plistlib.load(open(os.path.join(app_dir, "Info.plist"), "rb"))
    ok(info.get("SBAppUsesLocalNotifications") is True, "%s: SBAppUsesLocalNotifications = true (app di sistema + notifiche)" % deb)
    ok(info.get("UIBackgroundModes") == ["audio"], "%s: UIBackgroundModes = [audio] (solo audio)" % deb)
    ok(info["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationLandscapeRight", "UIInterfaceOrientationLandscapeLeft"] or
       set(info["UISupportedInterfaceOrientations"]) == {"UIInterfaceOrientationLandscapeRight", "UIInterfaceOrientationLandscapeLeft"}, "%s: solo orizzontale" % deb)

# ---------------- 1.0.6: Volume sveglia ----------------
import struct
sysv, vol, plr = rd("SVAlarmSystemVolume.m"), rd("SVAlarmVolume.m"), nocomment(rd("SVAlarmPlayer.m"))
sysv_nc = nocomment(sysv)
ok("NSClassFromString(@\"AVSystemController\")" in sysv_nc and "dlopen(" in sysv_nc and "Celestial.framework/Celestial" in sysv_nc, "volume: AVSystemController cercato a runtime (NSClassFromString + dlopen di Celestial)")
ok(not re.search(r"#\s*(import|include)\s*[<\"][^>\"]*(Celestial|AVSystemController)", sysv_nc), "volume: nessuna intestazione privata importata")
ok("define SV_VOL_CATEGORY @\"Audio/Video\"" in sysv_nc and "Audioplayer" not in sysv_nc, "volume: categoria reale @\"Audio/Video\" (\"Audioplayer\" non e' usata: non risulta reale)")
ok(sysv_nc.count("respondsToSelector:") >= 3 and "if (!k" in sysv_nc, "volume: classe nil e selettori protetti (respondsToSelector)")
ok("MPVolumeView" in sysv_nc and "UISlider" in sysv_nc and "sendActionsForControlEvents:UIControlEventValueChanged" in sysv_nc, "volume: ripiego MPVolumeView (cursore, setValue, ValueChanged)")
ok(sysv_nc.index("[self controller]") < sysv_nc.index("[self slider]"), "volume: AVSystemController primario, MPVolumeView ripiego")
ok("beginVolumeFade:fade" in plr and "[_vol restore]" in plr and "endVolume" in plr, "player: salita del volume e ripristino")
stop_body = re.search(r"- \(void\)stop \{(.*?)\n\}", plr, re.S).group(1)
ok("[self endVolume]" in stop_body, "player: stop (Stop e Posticipa) rimette il volume")
ok("UIApplicationDidEnterBackgroundNotification" in plr and "UIApplicationWillTerminateNotification" in plr, "player: volume rimesso anche in secondo piano e alla chiusura")
ok("restorePendingVolumeAtLaunch" in app and app.index("restorePendingVolumeAtLaunch") < app.index("makeKeyAndVisible"), "avvio: volume rimasto alzato -> rimesso al lancio")
ok("fade:-1" in plr and "preview:(NSInteger)index" in plr, "anteprima dell'editor: non tocca il volume di sistema")
ok("previewVolume" in lst and "[[SVAlarmCenter shared].store setVolume:" in lst and "Prova volume" in lst and "Volume sveglia" in lst, "elenco: cursore Volume sveglia + Prova volume")
ok(re.search(r"define SV_VOLUME_DEFAULT\s+0\.8f", rd("SVAlarmVolume.h")), "volume predefinito 0,8")
ok(not re.search(r"allowsBackgroundAudio|UIBackgroundModes", plr + sysv_nc), "volume: nessun hack di audio in background")
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), d])
    exe = open(os.path.join(d, "Applications/Sveglia.app/Sveglia"), "rb").read()
    magic, cpu, sub, ft, ncmds, sz, fl = struct.unpack("<7I", exe[:28]); off = 28; libs = []
    for _ in range(ncmds):
        cmd, csz = struct.unpack("<II", exe[off:off + 8])
        if cmd in (0xC, 0x80000018, 0x1F, 0x23): libs.append(exe[off + 24:off + csz].split(b"\0")[0].decode())
        off += csz
    ok(magic == 0xFEEDFACE and not any("Celestial" in l for l in libs) and any("MediaPlayer" in l for l in libs),
       "%s: Celestial NON e' collegato al build (solo dlopen), MediaPlayer si'" % deb)
    ok(b"Audio/Video" in exe and b"sharedAVSystemController" in exe, "%s: codice del volume presente nel binario" % deb)

# ---------------- 1.0.7: audio in secondo piano ----------------
ka, kan = rd("SVKeepAlive.m"), nocomment(rd("SVKeepAlive.m"))
pol, polh = nocomment(rd("SVAlarmAudioPolicy.m")), nocomment(rd("SVAlarmAudioPolicy.h"))
ctr = nocomment(rd("SVAlarmCenter.m"))
ok("AVAudioSessionCategoryOptionMixWithOthers" in kan and "setCategory:AVAudioSessionCategoryPlayback withOptions:o" in kan, "keep-alive: categoria Playback con MixWithOthers")
ok("[self activateMixing:NO]" in kan and "[self activateMixing:YES]" in kan and "o = mix ? AVAudioSessionCategoryOptionMixWithOthers : 0" in kan, "keep-alive: la suoneria esce da MixWithOthers (enterRingMode), il mantenimento ci rientra")
ok("numberOfLoops = -1" in kan and "sveglia_silenzio" in kan, "keep-alive: AVAudioPlayer in ripetizione infinita sul file silenzioso")
ok(not re.search(r"setCategory|setActive", plr), "player: nessun setCategory/setActive diretto (la sessione e' gestita solo da SVKeepAlive)")
ok("enterRingMode" in plr and "leaveRingMode" in plr and plr.count("leaveRingMode") >= 1, "player: entra/esce dalla modalita' suoneria")
ok(all(n in kan for n in ("AVAudioSessionInterruptionNotification", "AVAudioSessionMediaServicesWereResetNotification", "AVAudioSessionRouteChangeNotification")), "keep-alive: ascolta interruzioni, reset dei servizi multimediali e cambio uscita")
ok("interruptionEnded" in kan and "mediaServicesReset" in kan and "routeChangeWithReason" in kan and "keepAliveRingActive" in kan, "keep-alive: decisioni dalla macchina a stati; la suoneria riparte solo se non e' stata fermata")
ok("(r == 1 || r == 2 || r == 6 || r == 7)" in pol, "macchina a stati: il cambio di categoria (3) e' ignorato (niente cicli)")
ok(re.search(r"if \(!_wanted \|\| _inRing \|\| _resuming\) return;", kan), "keep-alive: nessuna riapertura rientrante")
ok("[SVKeepAlive shared] setWanted:[SVAlarmAudioPolicy keepAliveWantedForAlarms:" in ctr and ctr.index("setWanted") < ctr.index("removeAllPendingNotificationRequests"), "centro: a ogni modifica delle sveglie il keep-alive si accende/spegne (anche al lancio e a Stop)")
ok("[SVAlarmCenter shared] start]" in app and "alarmsChanged" in nocomment(rd("SVAlarmCenter.m")).split("- (void)start")[1].split("#pragma")[0], "avvio: start riprogramma e allinea il keep-alive")
ok(ctr.count("NSRunLoopCommonModes") >= 2 and "UIApplicationSignificantTimeChangeNotification" in ctr and "NSSystemClockDidChangeNotification" in ctr and "NSSystemTimeZoneDidChangeNotification" in ctr, "timer in secondo piano: run loop principale, ripassa a ora cambiata/fuso/ora legale")
ok("SV_BEAT_SECONDS" in ctr and "rearmFireTimer" in ctr and "SV_ARM_LEAD_SECONDS" in ctr, "timer: battito periodico + timer esatto riarmato sulla prossima occorrenza")
ok("armIfDue:n now:now healthy:[SVKeepAlive shared].healthy" in ctr, "armamento solo se il keep-alive e' sano")
ok("content.sound = nil" in ctr and "categoryIdentifier = SV_CATEGORY" in ctr and "UNNotificationAction" in ctr, "notifica muta senza suono, con i tasti Stop e Posticipa")
ok("completionHandler(UNNotificationPresentationOptionNone)" in ctr, "primo piano: willPresent -> Options None (come prima)")
ok("alarmCenterStopRequested" in clk and "alarmCenterSnoozeRequested" in clk and "SV_ACT_STOP" in ctr, "tasti della notifica collegati a Stop/Posticipa dell'orologio")
ok(clk.count("[[SVAlarmCenter shared] ringEnded]") == 2 and "[[SVAlarmCenter shared] ringBegan:e.fire]" in clk and "[[SVAlarmCenter shared] ringFailed]" in clk, "orologio: ringBegan / ringFailed all'avvio, ringEnded su Stop e Posticipa")
ok("pushSafetyTo" in ctr and "SVP_ID_SAFETY" in ctr and "removePendingNotificationRequestsWithIdentifiers:@[SVP_ID_SAFETY]" in ctr, "rete di sicurezza: si sposta in avanti sostituendo solo la sua notifica")
ok("if (_guard.ringing) return;" in ctr, "centro: durante la suoneria nessun rifacimento del piano (la rete non sparisce)")
ok("_wantAlarm && !_player.playing" in plr and "didEnterBackground" in plr, "player: in secondo piano la suoneria continua; il volume si rimette solo se il suono non gira")
# file silenzioso
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), d])
    sp = os.path.join(d, "Applications/Sveglia.app/sveglia_silenzio.wav")
    good = os.path.exists(sp)
    if good:
        w = wave.open(sp); fr = w.readframes(w.getnframes()); import array
        arr = array.array("h"); arr.frombytes(fr)
        good = w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getnframes() / w.getframerate() >= 1.0 and max(abs(x) for x in arr) == 1 and len(set(arr)) > 1 and os.path.getsize(sp) < 50000
    ok(good, "%s: sveglia_silenzio.wav presente (WAV PCM 16 bit mono, >= 1 s, solo +-1 LSB, non digitalmente nullo, < 50 kB)" % deb)
# suoni originali: generati da tools/make_sounds.py e identici ai file nel pacchetto
subprocess.check_call("python3 %s/tools/make_sounds.py > /dev/null" % ROOT, shell=True)
same = all(open(os.path.join(ROOT, "Sveglia/Resources", n), "rb").read() == open(os.path.join(tempfile.mkdtemp() if False else app_dir, n), "rb").read() for n in names + ["sveglia_silenzio.wav"])
ok(same, "suoni nel pacchetto == quelli rigenerati da tools/make_sounds.py (sintetizzati, nessun campione)")

# ---------------- 1.1: alba, buongiorno, suoni per dormire ----------------
hu = nocomment(rd("SVHubURL.m"))
allowed = set(re.findall(r'@"(/[a-z0-9./-]+)"', hu))
ok(allowed == {"/ora", "/spegni-tutto", "/camera", "/sveglie", "/sveglia/stop", "/luce-soffusa", "/buongiorno",
               "/buongiorno.wav", "/radio/swissclassic", "/radio/asp"}, "1.1: percorsi ammessi = elenco chiuso", str(sorted(allowed)))
hc = nocomment(rd("SVHubClient.m"))
ok(hc.count("SVBearer(") == 5 and hc.count('@"Bearer "') == 1, "1.1: il token si scrive in un solo punto (SVBearer)")
for meth in ("send:", "urlForPath:"):
    pass
m = re.search(r"- \(void\)send:.*?\n\}", hc, re.S)
ok(m and m.group(0).index("urlForPath:path") < m.group(0).index("SVBearer("), "1.1: send: controlla la whitelist PRIMA del token")
mt = nocomment(rd("SVMattino.m"))
ok("SVPollGate" not in mt and "noteStatus" not in mt, "1.1: le chiamate del mattino non fermano il controllo /ora (nessun SVPollGate)")
ok("speakText:" in mt and "oraLocale" in mt, "1.1: buongiorno con ripiego (voce iOS; senza hub almeno l'ora)")
plr = nocomment(rd("SVAlarmPlayer.m"))
m = re.search(r"- \(BOOL\)startAlarmSound:.*?\n\}", plr, re.S)
ok(m and "finishSpeech" in m.group(0), "1.1: una sveglia ferma subito il buongiorno")
m = re.search(r"- \(BOOL\)beginSpeech \{(.*?)\n\}", plr, re.S)
ok(m and "_wantAlarm" in m.group(1) and m.group(1).index("_wantAlarm") < m.group(1).index("prepareSession"), "1.1: il buongiorno non parte mai sopra una sveglia")
fin = re.search(r"- \(void\)finishSpeech:.*?\n\}", plr, re.S).group(0)
ok("endVolume" in fin and "leaveRingMode" in fin, "1.1: a fine buongiorno volume com'era e sessione al mantenimento")
cv = nocomment(rd("SVClockViewController.m"))
m = re.search(r"- \(void\)startRing:.*?\n\}", cv, re.S)
ok(m and "SVSleepPlayer shared] stopFading:NO" in m.group(0) and "stopSpeech" in m.group(0), "1.1: quando suona la sveglia si fermano suoni per dormire e voce")
m = re.search(r"- \(void\)ringStop \{(.*?)\n\}", cv, re.S)
ok(m and m.group(1).index("ringEnded") < m.group(1).index("alarmStopped"), "1.1: Stop: prima si chiude la suoneria (rete, notifiche), poi luce e voce")
ka = nocomment(rd("SVKeepAlive.m"))
ok("_alarmWanted || _mediaHold" in ka, "1.1: mantenimento = sveglie accese O suono per dormire")
sl = nocomment(rd("SVSleepPlayer.m"))
ok("SVAlarmSystemVolume" not in sl and "writeVolume" not in sl, "1.1: i suoni per dormire non toccano il volume di sistema")
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    d = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), d])
    sd = os.path.join(d, "var/mobile/Library/Sveglia/suoni")
    files = sorted(os.listdir(sd)) if os.path.isdir(sd) else []
    good = files == ["mare.wav", "pioggia.wav", "rumore.wav"]
    tot = 0
    for fn in files:
        w = wave.open(os.path.join(sd, fn)); tot += os.path.getsize(os.path.join(sd, fn))
        secs = w.getnframes() / 22050.0
        good = good and w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == 22050 and \
            (w.getnframes() == 22050 * 40 if fn == "rumore.wav" else 30 <= secs <= 45)
    app_sz = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(os.path.join(d, "Applications")) for f in fs)
    ok(good and tot < 6_000_000, "%s: suoni per dormire in /var (3 file WAV mono 22,05 kHz: rumore 40 s, pioggia e mare 30-45 s, %d byte); app nella partizione di sistema %d byte" % (deb, tot, app_sz))
    ok(app_sz < 5_000_000, "%s: parte di sistema piccola (< 5 MB)" % deb)
# suoni per dormire: dalla 1.1.3 solo il rumore bianco e' sintetico e riproducibile; pioggia e mare sono registrazioni CC0
import hashlib
SD_ = os.path.join(ROOT, "Sveglia/layout/var/mobile/Library/Sveglia/suoni")
sha_ = lambda f: hashlib.sha256(open(os.path.join(SD_, f), "rb").read()).hexdigest()
before = {f: sha_(f) for f in ("mare.wav", "pioggia.wav", "rumore.wav")}
subprocess.check_call("python3 %s/tools/make_sleep_sounds.py > /dev/null" % ROOT, shell=True)
after = {f: sha_(f) for f in before}
ok(before == after, "1.1.3: make_sleep_sounds.py non cambia nulla: rumore.wav rigenerato identico, pioggia e mare NON rigenerati")
ok(before["rumore.wav"] == "2d724e2be9184172a1e089194e821dc50d768b78ad3980b86cee665b211861b4", "1.1.3: rumore bianco invariato rispetto alla 1.1.2 (sha 2d724e2b...)")
ok(before["pioggia.wav"] == "0c0084bdc515638319131c2b4c8c9f07512410f40a4c6bab66c7d687b7c22775" and before["mare.wav"] == "b4a03a4852e830a3c59f8186590f005a55edefff8602f364ebc2ad5b3784183b", "1.1.3: pioggia e mare = i campioni scelti da [NOME] (sha 0c0084bd..., b4a03a48...)")
msg_ = open(os.path.join(ROOT, "tools/make_sleep_sounds.py")).read()
ok('write("pioggia.wav"' not in msg_ and 'write("mare.wav"' not in msg_ and msg_.count("write(") == 2, "1.1.3: make_sleep_sounds.py scrive solo rumore.wav")
src_ = open(os.path.join(ROOT, "SUONI-FONTI.txt")).read(); lg_ = open(os.path.join(ROOT, "LEGGIMI.txt")).read(); rt_ = open(os.path.join(ROOT, "README-TECNICO.md")).read()
ok(all(k in src_ for k in ("CC0", "Ylmir", "opengameart.org/content/rain-loopable", "Sadiquecat", "freesound.org/people/Sadiquecat/sounds/761859", "761859")), "1.1.3: SUONI-FONTI.txt: fonti e licenza CC0 di pioggia e mare")
ok("CC0" in lg_ and "SUONI-FONTI.txt" in lg_ and "CC0" in rt_ and "Sadiquecat" in rt_ and "Ylmir" in rt_, "1.1.3: fonte e licenza CC0 anche in LEGGIMI e README-TECNICO")
ss_ = nocomment(rd("SVSleepSources.m"))
ok(set(re.findall(r'@"(/radio/[a-z0-9]+)"', ss_)) <= allowed and set(re.findall(r'@"(/radio/[a-z0-9]+)"', ss_)) == {"/radio/swissclassic", "/radio/asp"}, "1.1.3: i percorsi radio dell'elenco sono tutti nella whitelist di SVHubURL")
ok("Ambient Sleeping Pill" in ss_ and "Rai" not in ss_ and "radio3" not in ss_ and "/radio/asp" in ss_ and "/radio/swissclassic" in ss_, "1.1.3: elenco radio = Radio Swiss Classic + «Ambient Sleeping Pill»; niente Rai Radio 3")
sp_ = nocomment(rd("SVSleepPlayer.m"))
ok("Rai" not in sp_ and "radio3" not in sp_ and "SVSleepSources" in sp_, "1.1.3: SVSleepPlayer usa SVSleepSources, senza Rai")
st_ = nocomment(rd("SVSettings.m"))
ok("sonnoSorgenteSchema" in st_ and "SV_SLEEP_SCHEMA" in st_ and "sourceForStored" in st_, "1.1.3: la preferenza salvata si migra (schema): Rai Radio 3 -> Radio Swiss Classic")
ok(re.search(r"- \(void\)startRing:[^{]*\{\s*_ringEvent = e;\s*(?:\[\[SVMattino shared\] ringStarted:e\];\s*)?notify_post\(\"ch.isan.sveglia.squillo.inizio\"\)", cv) and
   re.search(r"- \(void\)endRing \{[^}]*notify_post\(\"ch.isan.sveglia.squillo.fine\"\)", cv), "1.1: avviso Darwin inizio/fine squillo (tasti luci disattivi mentre suona)")
lu = nocomment(open(os.path.join(ROOT, "SvegliaLuci/Listener.m")).read())
ok("squillo.inizio" in lu and "squillo.fine" in lu and "if (Squilla()) {" in lu and lu.index("if (Squilla())") < lu.index("event.handled = YES"), "luci: durante lo squillo il tasto non si consuma e non si chiama il hub")
logs = re.findall(r"NSLog\(([^;]*)\);", lu)
ok(set(re.findall(r'@"(/[a-z-]+)"', lu)) == {"/spegni-camera", "/camera"} and logs and not any(re.search(r",\s*tok\b", l) or "Bearer" in l for l in logs), "luci: solo /spegni-camera e /camera (17 dic 2026: volume su = Camera; mai /spegni-tutto); il token non va nel log (%d NSLog)" % len(logs))
ok('Post([name isEqualToString:L_SPEGNI] ? @"/spegni-camera" : @"/camera", Hubs(), 0);' in lu, "luci (scambio 17 dic 2026): volume giu' -> /spegni-camera, volume su -> /camera")
cvs = nocomment(rd("SVClockViewController.m"))
m_tc = re.search(r"- \(void\)tapCamera \{(.*?)\n\}", cvs, re.S)
ok(m_tc and "path:SV_PATH_SOFFUSA" in m_tc.group(1) and "SV_PATH_CAMERA" not in m_tc.group(1), "scambio 17 dic 2026: il tasto Camera dell'app manda /luce-soffusa")
hr = nocomment(rd("SVHubResult.m")); hh = rd("SVHubResult.h")
ok('#define SV_PATH_SOFFUSA @"/luce-soffusa"' in hh and "[path isEqualToString:SV_PATH_CAMERA] || [path isEqualToString:SV_PATH_SOFFUSA]" in hr, "scambio 17 dic 2026: la risposta di /luce-soffusa si legge come /camera (Camera accesa/spenta)")
ok("if (![la listenerForEvent:e])" in lu and "if (first)" in lu, "luci: gesti assegnati solo la prima volta e solo se liberi")
mt2 = nocomment(rd("SVMattino.m"))
ok("La sveglia" in mt2 and "è appena suonata" in mt2 and "E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi" in mt2 and "Ricordati di controllare" not in mt2 and "con calma" not in mt2 and "Buongiorno [NOME]." in mt2 and "Sono le" not in mt2, "1.1.2: ripiego iOS = stessa frase del hub 0.3.3 (ora della sveglia, «E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi.», [NOME])")
ok('@"h"' in mt2 and '@"m"' in mt2 and "snooze" in mt2 and "_ringH = e.hour" in mt2, "1.1.1: il Posticipo manda al hub l'ora ORIGINALE (h, m)")
ok("[[SVMattino shared] ringStarted:e]" in nocomment(rd("SVClockViewController.m")), "1.1.1: all'inizio dello squillo l'app ricorda l'ora della sveglia")
# 1.1.2: orientamento di partenza = tasto Home a SINISTRA (UIInterfaceOrientationLandscapeLeft) = tasti volume IN ALTO; la rotazione resta
for deb in ("sveglia.deb", "fallback/sveglia-1.1.3-platform.deb"):
    dd = tempfile.mkdtemp(); subprocess.check_call(["dpkg-deb", "-x", os.path.join(ROOT, deb), dd])
    inf = plistlib.load(open(os.path.join(dd, "Applications/Sveglia.app/Info.plist"), "rb"))
    ok(inf["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"] and inf["UIInterfaceOrientation"] == "UIInterfaceOrientationLandscapeLeft",
       "%s: 1.1.2 orientamento iniziale LandscapeLeft (primo), entrambi gli orizzontali supportati" % deb)
for vc in ("SVClockViewController", "SVAlarmListViewController", "SVSettingsViewController", "SVSleepViewController", "SVAlarmEditorViewController"):
    t = nocomment(rd(vc + ".m"))
    ok("shouldAutorotate { return YES; }" in t and "supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }" in t and
       "preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }" in t and "LandscapeRight" not in t,
       "1.1.2: %s: rotazione ammessa tra i due orizzontali, preferito LandscapeLeft (volume in alto)" % vc)
print("\n%d/%d prove superate" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
