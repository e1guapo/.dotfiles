#!/bin/sh
# Install memory-pressure policy under /etc:
#   - user.slice MemoryHigh throttle (so one runaway process cannot freeze the box)
#   - vm.swappiness tuned for zram-only swap
#   - zram device sizing and compression algorithm
#   - magic SysRq, so a wedged session can be recovered without cutting power
#
# All three are system-level and therefore outside Guix Home's reach; it does
# not manage /etc.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

SLICE_SOURCE="$SCRIPT_DIR/../files/etc/systemd/system/user.slice.d/50-memory-policy.conf"
SLICE_DEST="/etc/systemd/system/user.slice.d/50-memory-policy.conf"

SYSCTL_SOURCE="$SCRIPT_DIR/../files/etc/sysctl.d/90-zram-swappiness.conf"
SYSCTL_DEST="/etc/sysctl.d/90-zram-swappiness.conf"

SYSRQ_SOURCE="$SCRIPT_DIR/../files/etc/sysctl.d/91-sysrq.conf"
SYSRQ_DEST="/etc/sysctl.d/91-sysrq.conf"

ZRAM_SOURCE="$SCRIPT_DIR/../files/etc/systemd/zram-generator.conf"
ZRAM_DEST="/etc/systemd/zram-generator.conf"

for f in "$SLICE_SOURCE" "$SYSCTL_SOURCE" "$SYSRQ_SOURCE" "$ZRAM_SOURCE"; do
    if [ ! -f "$f" ]; then
        printf 'install_memory_policy: missing source file: %s\n' "$f" >&2
        exit 1
    fi
done

sudo install -m 644 -D "$SLICE_SOURCE" "$SLICE_DEST"
sudo install -m 644 -D "$SYSCTL_SOURCE" "$SYSCTL_DEST"
sudo install -m 644 -D "$SYSRQ_SOURCE" "$SYSRQ_DEST"
sudo install -m 644 -D "$ZRAM_SOURCE" "$ZRAM_DEST"

printf 'Installed %s\n' "$SLICE_DEST"
printf 'Installed %s\n' "$SYSCTL_DEST"
printf 'Installed %s\n' "$SYSRQ_DEST"
printf 'Installed %s\n' "$ZRAM_DEST"

# Apply without a reboot. daemon-reload re-reads the slice drop-in; setting
# MemoryHigh on the live slice takes effect immediately, no session restart.
sudo systemctl daemon-reload
sudo sysctl --system >/dev/null

# The zram change is deliberately NOT applied here. Resizing the device means
# swapoff, which faults every swapped page back into RAM at once -- several
# gigabytes, on a box that is short enough on RAM to care. Doing that silently
# inside an installer is a good way to trigger the exact stall this policy
# exists to prevent. It takes effect on the next boot; reboot when convenient.
printf '\nActive settings:\n'
printf '  user.slice MemoryHigh = %s\n' \
    "$(systemctl show user.slice -p MemoryHigh --value)"
printf '  vm.swappiness         = %s\n' "$(sysctl -n vm.swappiness)"
printf '  kernel.sysrq          = %s\n' "$(sysctl -n kernel.sysrq)"
printf '  zram0 (live)          = %s disksize, %s\n' \
    "$(numfmt --to=iec "$(cat /sys/block/zram0/disksize)" 2>/dev/null || echo '?')" \
    "$(sed 's/.*\[\([^]]*\)\].*/\1/' /sys/block/zram0/comp_algorithm 2>/dev/null || echo '?')"
printf '  zram0 (on next boot)  = per %s\n' "$ZRAM_DEST"
