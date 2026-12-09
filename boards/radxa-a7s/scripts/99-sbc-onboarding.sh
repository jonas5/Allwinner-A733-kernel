#!/bin/sh
# Show non-blocking first-boot tip with host IP; never hijack login with forced TUI
if [ -t 0 ] && [ ! -f /var/lib/misc/.sbc_onboarding_done ] && [ ! -f /var/lib/radxa/.onboarding_done ] && [ ! -f /var/lib/orangepi/.onboarding_done ] && [ ! -f /var/lib/bananapi/.onboarding_done ]; then
  HOST_IPS=$(hostname -I 2>/dev/null | xargs || true)
  [ -n "$HOST_IPS" ] || HOST_IPS="(pending DHCP)"
  echo ""
  echo "[*] Host IP address(es): ${HOST_IPS}"
  echo "[*] First-boot setup is optional: run 'sudo sbc-onboarding' anytime to set password, mirror, or timezone."
  echo ""
fi
