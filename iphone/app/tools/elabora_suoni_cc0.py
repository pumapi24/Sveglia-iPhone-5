"""Elaborazione (1.1.3) dei suoni CC0 per dormire: pioggia.wav e mare.wav. NON fa parte della build: e' la ricetta con cui sono stati
ottenuti i due file gia' presenti in Sveglia/layout/var/mobile/Library/Sveglia/suoni (vedi SUONI-FONTI.txt per fonti e licenze).
Servono (non inclusi): fonti/rain/3.mp3 (OpenGameArt "Rain (loopable)", Ylmir, CC0) e sea_full.npy (anteprima mp3 Freesound 761859,
Sadiquecat, CC0, mono 22050 Hz, float64). Percorsi di uscita da adattare. Python + numpy + scipy + ffmpeg."""
import os, subprocess, numpy as np, wave
from scipy.signal import butter, sosfilt, sosfiltfilt
SR=22050
OUT=os.environ.get("SUONI_OUT", "campioni/suoni/")   # [PERCORSO]
def load(path, start=0, dur=None, sr=SR):
    cmd=["ffmpeg","-v","error","-ss",str(start)]+(["-t",str(dur)] if dur else [])+["-i",path,"-ac","1","-ar",str(sr),"-f","f64le","-"]
    return np.frombuffer(subprocess.run(cmd,capture_output=True).stdout,dtype=np.float64).copy()
def filt(x,hp,lp,order=4):
    sos=butter(order,[hp,lp],btype="band",fs=SR,output="sos"); return sosfiltfilt(sos,x)
def env_db(x,win=SR//2):
    n=len(x)//win; return 20*np.log10(np.sqrt(np.array([np.mean(x[i*win:(i+1)*win]**2) for i in range(n)]))+1e-9)
def xfade_loop(x,L,X):
    """x ha almeno L+X campioni: i primi X si fondono (equal-power) con gli X oltre L -> loop di L campioni senza salti."""
    a=x[:L].copy(); tail=x[L:L+X]
    t=np.linspace(0,np.pi/2,X); a[:X]=a[:X]*np.sin(t)+tail*np.cos(t); return a
def norm(x,rms_db):
    g=10**(rms_db/20)/np.sqrt(np.mean(x**2)); y=x*g
    for _ in range(6):                       # limitatore morbido (tanh) + riallineo RMS
        if np.max(np.abs(y))<=0.89: break
        y=0.89*np.tanh(y/0.89); y*=10**(rms_db/20)/np.sqrt(np.mean(y**2))
    return y
def save(name,x):
    pcm=(np.clip(x,-1,1)*32767).astype("<i2")
    with wave.open(OUT+name,"wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
def seam(x):
    """metriche del giunto: salto fra ultimo e primo campione vs tipico, differenza di livello 0.5s prima/dopo il giunto"""
    d=np.abs(np.diff(x)); j=abs(x[0]-x[-1]); 
    a=np.sqrt(np.mean(x[-SR//2:]**2)); b=np.sqrt(np.mean(x[:SR//2]**2))
    return "salto giunto %.4f (p99 salti normali %.4f), livello coda/testa %.1f/%.1f dB"%(j,np.percentile(d,99),20*np.log10(a),20*np.log10(b))

# ---- MARE: spiaggia Saint-Cyprien (Freesound 761859, CC0) dal secondo 168 ----
full=np.load("sea_full.npy"); 
start=168.0; X=int(3.0*SR)
best=None
for L_s in np.arange(36,44.01,0.25):
    L=int(L_s*SR); s0=int(start*SR)
    seg=full[s0:s0+L+X]
    # scelgo L che minimizza lo scarto d'inviluppo fra inizio e punto di giunzione
    a=np.sqrt(np.mean(seg[L:L+X]**2)); b=np.sqrt(np.mean(seg[:X]**2)); sc=abs(20*np.log10(a/b))
    if best is None or sc<best[0]: best=(sc,L_s)
L=int(best[1]*SR); seg=full[int(start*SR):int(start*SR)+L+X]
mare=filt(seg,45,6000,2)   # taglio rimbombo <45 Hz e fruscio >6 kHz (morbido)
mare=xfade_loop(mare,L,X)
w=int(0.6*SR); pad=np.concatenate([mare[-3*SR:],mare,mare[:3*SR]])          # inviluppo circolare
env=np.sqrt(np.convolve(pad**2,np.hanning(w)/np.hanning(w).sum(),'same'))[3*SR:-3*SR]+1e-6
gain=(env/np.median(env))**-0.30; mare=mare*gain                           # comprime ~30% la dinamica: onde udibili ma senza botti
mare=norm(mare,-21)
save("mare-nuovo-spiaggia-CC0.wav",mare)
e=env_db(mare); print("MARE  durata %.2fs  rms %.1f dBFS  picco %.1f dBFS  dinamica onde (p95-p5, 0.5s) %.1f dB"%(len(mare)/SR,20*np.log10(np.sqrt(np.mean(mare**2))),20*np.log10(np.max(np.abs(mare))),np.percentile(e,95)-np.percentile(e,5)),"\n   ",seam(mare))
print("    envelope 0.5s dB:"," ".join("%d"%v for v in e))

# ---- PIOGGIA: Ylmir 'Rain (loopable)' CC0 ----
for name,src,lp,rms in [("pioggia-nuova-A-morbida-CC0.wav","fonti/rain/3.mp3",3800,-21),("pioggia-nuova-B-CC0.wav","fonti/rain/1.mp3",5000,-21)]:
    r=load(src); r=filt(r,70,lp,4)
    # le tracce sono dichiarate loopabili: verifico il giunto; se serve, sfumo 1.5 s
    print(name,"giunto originale:",seam(r))
    Xr=int(1.5*SR); r2=np.concatenate([r,r[:Xr]]); r2=xfade_loop(r2,len(r),Xr)  # fonde la testa con la testa stessa? no: usa coda->testa
    # coda reale: ultimi Xr campioni sfumano nella testa
    tail=r[-Xr:]; head=r[:Xr]; t=np.linspace(0,np.pi/2,Xr)
    r3=r.copy(); r3[:Xr]=head*np.sin(t)+tail*np.cos(t); r3=r3[:-Xr]
    r3=norm(r3,rms); save(name,r3)
    e=env_db(r3)
    print("  durata %.2fs rms %.1f picco %.1f dBFS, variazione 0.5s p95-p5 %.1f dB"%(len(r3)/SR,20*np.log10(np.sqrt(np.mean(r3**2))),20*np.log10(np.max(np.abs(r3))),np.percentile(e,95)-np.percentile(e,5)),"\n  giunto dopo:",seam(r3))
    X_=np.abs(np.fft.rfft(r3))**2; fr=np.fft.rfftfreq(len(r3),1/SR)
    print("  centroide %.0f Hz, >4 kHz %.1f%%"%((fr*X_).sum()/X_.sum(),100*X_[fr>4000].sum()/X_.sum()))
