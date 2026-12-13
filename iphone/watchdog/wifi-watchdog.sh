#!/bin/bash
# wifi-watchdog.sh - every 300 s (launchd com.[NOME].wifiwatchdog): if [HOST_HUB] (10.77.0.1) is unreachable
# 2 checks in a row AND >= 600 s since the last reset, restart wifid to force a Wi-Fi rejoin.
# Uses only bash builtins + /bin/date /bin/mv /bin/sleep /usr/bin/killall (iOS 10 has no ping/curl/tail/wc).
TARGETS=${WD_TARGETS:-"10.77.0.1:22 10.77.0.1:8077"}
LOG=${WD_LOG:-/var/log/wifi-watchdog.log}
FAILF=${WD_FAIL:-/tmp/wifi_wd_fail}
LASTF=${WD_LAST:-/tmp/wifi_wd_last_reset}
OKF=${WD_OKLOG:-/tmp/wifi_wd_last_oklog}
MAXLINES=200; NEEDFAIL=2; COOLDOWN=600; OKEVERY=3600
now() { /bin/date +%s 2>/dev/null || echo 0; }
rdnum() { local v=0; [ -f "$1" ] && read -r v < "$1" 2>/dev/null; case "$v" in ""|*[!0-9]*) v=0 ;; esac; echo "$v"; }
log() {
    local ts L n i
    ts=$(/bin/date "+%Y-%m-%d %H:%M:%S" 2>/dev/null) || ts="date?"
    echo "$ts $*" >> "$LOG"
    mapfile -t L < "$LOG"
    n=${#L[@]}
    if [ "$n" -gt "$MAXLINES" ]; then
        { for ((i=n-MAXLINES; i<n; i++)); do echo "${L[$i]}"; done; } > "$LOG.tmp" && /bin/mv -f "$LOG.tmp" "$LOG"
    fi
}
probe() {   # probe host port -> 0 if TCP connect succeeds within ~4 s
    ( exec 3<>"/dev/tcp/$1/$2" ) 2>/dev/null &
    local pid=$! i=0
    while [ $i -lt 4 ]; do kill -0 $pid 2>/dev/null || break; /bin/sleep 1; i=$((i+1)); done
    if kill -0 $pid 2>/dev/null; then kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null; return 1; fi
    wait $pid
}
ok=0
for t in $TARGETS; do probe "${t%:*}" "${t#*:}" && { ok=1; break; }; done
t=$(now); fails=$(rdnum "$FAILF")
if [ "$ok" = 1 ]; then
    lastok=$(rdnum "$OKF")
    if [ "$fails" -gt 0 ] || [ $((t-lastok)) -ge "$OKEVERY" ]; then
        log "OK [HOST_HUB] reachable (previous consecutive fails: $fails)"; echo "$t" > "$OKF"
    fi
    echo 0 > "$FAILF"
    exit 0
fi
fails=$((fails+1)); echo "$fails" > "$FAILF"
last=$(rdnum "$LASTF")
if [ "$fails" -ge "$NEEDFAIL" ] && [ $((t-last)) -ge "$COOLDOWN" ]; then
    if [ "${WD_DRYRUN:-0}" = 1 ]; then log "DRYRUN FAIL #$fails -> would killall wifid"; else
        log "FAIL #$fails ([HOST_HUB] unreachable) -> killall wifid"
        /usr/bin/killall wifid 2>/dev/null || log "WARN: killall wifid failed"
    fi
    echo "$t" > "$LASTF"; echo 0 > "$FAILF"
else
    log "FAIL #$fails ([HOST_HUB] unreachable); no reset yet (need $NEEDFAIL fails, cooldown ${COOLDOWN}s, since last reset $((t-last))s)"
fi
exit 0
