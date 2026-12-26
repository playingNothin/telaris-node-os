# Telaris Node OS — root's interactive profile
# Live/portable mode: print a hint (do NOT auto-start the installer — the
# USB is the portable OS itself; installing is an explicit choice).
if [ -n "${PS1:-}" ] && [ -f /run/telaris-live-source ] && [ "$(tty 2>/dev/null)" = "/dev/tty1" ]; then
	echo
	echo "=============================================================="
	echo " Telaris Node OS — modo portátil (live)"
	echo "=============================================================="
	echo "Sistema em execução na RAM. Para instalar em um disco: telaris-install"
	echo "Resumo do nó: telaris-info"
	echo
fi

# First live login: ask for the Wi-Fi password once (saved to the persist
# overlay -> /etc/telaris/wifi.psk; not stored in the image).
if [ -f /run/telaris-live-source ] && [ "$(tty 2>/dev/null)" = "/dev/tty1" ]; then
	. /etc/telaris/telaris.conf 2>/dev/null
	if [ -n "${TELARIS_WIFI_SSID:-}" ] && [ ! -s /etc/telaris/wifi.psk ] && [ -z "${TELARIS_WIFI_PSK:-}" ]; then
		printf 'Senha do Wi-Fi "%s" (deixe vazio p/ pular): ' "$TELARIS_WIFI_SSID"
		IFS= read -r _psk
		if [ -n "$_psk" ]; then
			printf '%s\n' "$_psk" > /etc/telaris/wifi.psk
			chmod 600 /etc/telaris/wifi.psk
			rc-service telaris-wifi restart 2>/dev/null || rc-service telaris-wifi start 2>/dev/null
		fi
		unset _psk
	fi
fi
