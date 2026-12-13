#!/bin/bash
echo "Incolla il token dell'iPhone (non si vede mentre lo scrivi) e premi Invio."
read -rsp 'Token: ' T; echo; if [ -n "$T" ]; then printf '%s' "$T" | ssh iphone5 'umask 077; F=/var/mobile/Library/Preferences/ch.isan.sveglia.token; cat > "$F.tmp" && chown 501:501 "$F.tmp" && chmod 600 "$F.tmp" && mv -f "$F.tmp" "$F" && echo OK'; else echo 'Token vuoto: niente inviato'; fi; unset T
echo; read -p "Premi Invio per chiudere." _
