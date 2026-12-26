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
