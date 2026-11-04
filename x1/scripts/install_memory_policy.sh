#!/bin/sh
# Install memory-pressure policy under /etc:
#   - user.slice MemoryHigh throttle (so one runaway process cannot freeze the box)
#   - vm.swappiness tuned for zram-only swap
#
# Both are system-level and therefore outside Guix Home's reach; it does not
# manage /etc.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

SLICE_SOURCE="$SCRIPT_DIR/../files/etc/systemd/system/user.slice.d/50-memory-policy.conf"
SLICE_DEST="/etc/systemd/system/user.slice.d/50-memory-policy.conf"

SYSCTL_SOURCE="$SCRIPT_DIR/../files/etc/sysctl.d/90-zram-swappiness.conf"
SYSCTL_DEST="/etc/sysctl.d/90-zram-swappiness.conf"

for f in "$SLICE_SOURCE" "$SYSCTL_SOURCE"; do
    if [ ! -f "$f" ]; then
        printf 'install_memory_policy: missing source file: %s\n' "$f" >&2
        exit 1
    fi
done

sudo install -m 644 -D "$SLICE_SOURCE" "$SLICE_DEST"
sudo install -m 644 -D "$SYSCTL_SOURCE" "$SYSCTL_DEST"

printf 'Installed %s\n' "$SLICE_DEST"
printf 'Installed %s\n' "$SYSCTL_DEST"

# Apply without a reboot. daemon-reload re-reads the slice drop-in; setting
# MemoryHigh on the live slice takes effect immediately, no session restart.
sudo systemctl daemon-reload
sudo sysctl --system >/dev/null

printf '\nActive settings:\n'
printf '  user.slice MemoryHigh = %s\n' \
    "$(systemctl show user.slice -p MemoryHigh --value)"
printf '  vm.swappiness         = %s\n' "$(sysctl -n vm.swappiness)"
