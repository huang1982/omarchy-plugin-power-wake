#!/bin/bash
# One-time setup for the huang.power bar plugin.
#
# Installs the RTC alarm helper and a polkit rule that lets the local active
# session set or cancel the alarm without a password. Run once as root:
#
#   sudo ~/.config/omarchy/plugins/huang.power/install.sh
#
# Remove with:
#   sudo rm /usr/local/bin/omarchy-wake-alarm \
#           /etc/polkit-1/rules.d/50-omarchy-wake-alarm.rules
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Run as root: sudo $0" >&2
  exit 1
fi

install -d -m 0755 /usr/local/bin
cat > /usr/local/bin/omarchy-wake-alarm <<'HELPER'
#!/bin/bash
# Set, clear or show the RTC wake alarm (minutes from now).
# Run through pkexec; a polkit rule in /etc/polkit-1/rules.d lets the local
# active session call it without a password.
set -euo pipefail

RTC=/sys/class/rtc/rtc0/wakealarm

usage() {
  echo "usage: omarchy-wake-alarm set <minutes> | cancel | show" >&2
  exit 2
}

case "${1:-show}" in
  set)
    minutes="${2:-}"
    [[ ${minutes} =~ ^[0-9]+$ ]] || usage
    (( minutes >= 1 && minutes <= 10080 )) || usage
    # Clear a pending alarm first; some RTC drivers refuse a second write.
    echo 0 > "$RTC"
    sleep 0.2
    echo $(( $(date +%s) + minutes * 60 )) > "$RTC"
    cat "$RTC"
    ;;
  cancel)
    echo 0 > "$RTC"
    ;;
  show)
    cat "$RTC"
    ;;
  *)
    usage
    ;;
esac
HELPER
chmod 0755 /usr/local/bin/omarchy-wake-alarm

install -d -m 0755 /etc/polkit-1/rules.d
cat > /etc/polkit-1/rules.d/50-omarchy-wake-alarm.rules <<'RULES'
// Allow the local, active session to set or cancel the RTC wake alarm.
polkit.addRule(function(action, subject) {
  if (action.id === "org.freedesktop.policykit.exec" &&
      action.lookup("program") === "/usr/local/bin/omarchy-wake-alarm" &&
      subject.local && subject.active) {
    return polkit.Result.YES
  }
})
RULES

systemctl restart polkit.service 2>/dev/null || true

echo "Installed /usr/local/bin/omarchy-wake-alarm"
echo "Test: pkexec /usr/local/bin/omarchy-wake-alarm show"
