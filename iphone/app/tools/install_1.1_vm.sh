#!/bin/bash
# Sveglia 1.1 - installazione sull'iPhone DALLA VM (dopo il via di Revisan). Non chiede password: ssh iphone5 come sempre.
# Ordine: Substrate -> safe mode -> PreferenceLoader -> RocketBootstrap -> Flipswitch -> Activator -> Sveglia 1.1 -> Sveglia Luci -> respring.
# Ritorno indietro: vedi in fondo (ROLLBACK).
set -euo pipefail
D=~/sveglia11-debs
declare -A SHA=(
 [mobilesubstrate_0.9.6200_iphoneos-arm.deb]=MD5:dede69f5127ab485407a3f6aba17c31f
 [com.saurik.substrate.safemode_0.9.6001_iphoneos-arm.deb]=MD5:5e9905d35c71075b2a7f0aed5cd4b1db
)
cd "$D"
echo "== integrita' (sha256/md5 nella VM) =="; cat SHA256SUMS; sha256sum -c SHA256SUMS
for f in "${!SHA[@]}"; do want=${SHA[$f]#MD5:}; got=$(md5sum "$f" | cut -d' ' -f1); [ "$got" = "$want" ] && echo "$f: OK (md5)" || { echo "$f: ROTTO"; exit 1; }; done
echo "== spazio sull'iPhone =="; ssh iphone5 'df -h / /var'
ORD="mobilesubstrate_0.9.6200_iphoneos-arm.deb com.saurik.substrate.safemode_0.9.6001_iphoneos-arm.deb preferenceloader_2.2.6_iphoneos-arm.deb com.rpetrich.rocketbootstrap_1.0.10~beta1_iphoneos-arm.deb com.a3tweaks.flipswitch_1.0.16_iphoneos-arm.deb libactivator_1.9.13_iphoneos-arm.deb sveglia-1.1.0.deb sveglia-luci-1.0.0.deb"
ssh iphone5 'mkdir -p /var/root/sveglia11 && rm -f /var/root/sveglia11/*.deb'
for f in $ORD; do scp -q "$f" "iphone5:/var/root/sveglia11/$f"; a=$(sha256sum "$f" | cut -d' ' -f1); b=$(ssh iphone5 "cat '/var/root/sveglia11/$f'" | sha256sum | cut -d' ' -f1); [ "$a" = "$b" ] && echo "copiato $f INTEGRO" || { echo "$f ROTTO sul telefono"; exit 1; }; done
echo "== dpkg -i (uno alla volta, stop al primo errore) =="
for f in $ORD; do echo "-- $f"; ssh iphone5 "dpkg -i '/var/root/sveglia11/$f'"; done
ssh iphone5 'su mobile -c /usr/bin/uicache; rm -f /var/root/sveglia11/*.deb; dpkg -l | grep -E "substrate|activator|preferenceloader|flipswitch|rocketbootstrap|ch.isan"'
echo "== respring (Substrate carica Activator e Sveglia Luci) =="
ssh iphone5 'killall -9 SpringBoard'
echo "FINE. Riaprire l'app Sveglia sull'iPhone."
# ROLLBACK (dalla VM, funziona anche se SpringBoard non parte: ssh non dipende da SpringBoard):
#   ssh iphone5 'dpkg -r ch.isan.sveglia.luci libactivator com.a3tweaks.flipswitch com.rpetrich.rocketbootstrap preferenceloader com.saurik.substrate.safemode mobilesubstrate; killall -9 SpringBoard'
#   app 1.0.7: scp ~/sveglia-1.0.7.deb iphone5:/tmp/sveglia.deb && ssh iphone5 'dpkg -i /tmp/sveglia.deb && su mobile -c /usr/bin/uicache'
#   Solo il tweak delle luci:  ssh iphone5 'dpkg -r ch.isan.sveglia.luci; killall -9 SpringBoard'
