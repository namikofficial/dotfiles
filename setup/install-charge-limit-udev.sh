#!/usr/bin/env bash
# Allow the desktop user's group to adjust battery charge thresholds through
# /sys/class/power_supply/*/charge_control_end_threshold (or the older
# charge_stop_threshold attribute). noxd writes these attributes for the shell
# power controls and the battery.conservation setting.
#
# Only batteries that actually expose the attribute are matched; on hardware
# without firmware charge control (for example many ACPI "Notebook BAT"
# batteries) this rule is a no-op and the shell reports "not supported".
set -euo pipefail

RULE_FILE="${CHARGE_LIMIT_RULE_FILE:-/etc/udev/rules.d/85-noxflow-charge-limit.rules}"
GROUP="${NOXFLOW_CHARGE_GROUP:-wheel}"

if [[ "${EUID}" -ne 0 ]]; then
  exec sudo -- "$0" "$@"
fi

cat >"$RULE_FILE" <<EOF
# Installed by setup/install-charge-limit-udev.sh
SUBSYSTEM=="power_supply", ATTR{charge_control_end_threshold}=="?*", RUN+="/bin/chgrp ${GROUP} /sys%p/charge_control_end_threshold", RUN+="/bin/chmod 0664 /sys%p/charge_control_end_threshold"
SUBSYSTEM=="power_supply", ATTR{charge_stop_threshold}=="?*", RUN+="/bin/chgrp ${GROUP} /sys%p/charge_stop_threshold", RUN+="/bin/chmod 0664 /sys%p/charge_stop_threshold"
EOF
chmod 0644 "$RULE_FILE"

udevadm control --reload-rules
udevadm trigger --subsystem-match=power_supply
udevadm settle

echo "Installed $RULE_FILE (group $GROUP). Re-login if your session predates group membership."
