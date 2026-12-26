# Telaris Node OS — root's interactive profile
# In the live/installer environment, offer the installer automatically on
# the first console.  A normal installed system does nothing here.
if [ -n "${PS1:-}" ] && [ -z "${TELARIS_NO_INSTALL:-}" ] && [ -f /run/telaris-live-source ] \
   && [ "$(tty 2>/dev/null)" = "/dev/tty1" ]; then
	echo
	echo "=============================================================="
	echo " Telaris Node OS — ambiente live (instalador)"
	echo "=============================================================="
	echo "Este é o ambiente live. Para instalar no disco do LG: telaris-install"
	echo "Para testar sem instalar, basta usar o sistema normalmente."
	echo
	/usr/local/bin/telaris-install || true
	echo
	echo "Instalador encerrado — você está no shell do ambiente live."
	echo "Para instalar novamente: telaris-install"
fi
