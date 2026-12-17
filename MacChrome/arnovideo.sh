#!/bin/bash
# ARNOCUT Prova: apre la pagina di prova di ARNOCUT in una finestra di Google Chrome senza barra degli indirizzi.
URL="https://maarnone52-oss.github.io/Prove/arnovideo/?mac=1"
# convertitore dei video HEVC dell'iPhone: resta acceso in sottofondo, solo su questo Mac
D="$(cd "$(dirname "$0")" && pwd)"
[ -x "$D/ArnoConvert" ] && nohup "$D/ArnoConvert" >/dev/null 2>&1 &
if open -Ra "Google Chrome" >/dev/null 2>&1; then
  open -na "Google Chrome" --args --app="$URL" --window-size=1280,860
else
  osascript -e 'display dialog "ARNOCUT Prova ha bisogno di Google Chrome.\n\nSu Catalina serve la versione 128, l'"'"'ultima compatibile. Ora si apre la pagina di Chrome: installalo, poi riapri ARNOCUT Prova." buttons {"OK"} default button 1 with title "ARNOCUT Prova" with icon caution' >/dev/null 2>&1
  open "https://www.google.com/chrome/"
fi
