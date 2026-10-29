# X1 Troubleshooting

## Dock Charging Not Detected Until Multiple Replugs

### Symptoms

After connecting the Thunderbolt dock, the laptop doesn't register AC power —
`cat /sys/class/power_supply/AC/online` reads `0` and the battery icon still
shows "on battery" — even though the dock is fully seated. Disconnecting and
reconnecting the cable one or more times eventually makes it register.

### Cause

`dmesg`/`journalctl -k` shows `ucsi_acpi USBC000:00: possible UCSI driver bug 4`
around the failed connect. This is a known upstream kernel/firmware race in the
`ucsi_acpi` driver: the embedded controller (EC) doesn't answer a UCSI PPM
command correctly during that particular connector-state transition, so the
kernel's UCSI state machine never gets a valid status and no `power_supply`
uevent fires. It is not a missed udev event — there is nothing in sysfs to
re-trigger, because the driver itself never received a usable connector state
that cycle. Tracked upstream at
[kernel bugzilla #217960](https://bugzilla.kernel.org/show_bug.cgi?id=217960)
and still an open problem as of recent (2026) LKML threads; one proposed fix
is disabling `ucsi_acpi` entirely on affected Lenovo firmware, but that risks
breaking Thunderbolt alt-mode/dock enumeration that currently works fine here.

### Fix

None at the dotfiles/udev level — this needs an upstream kernel fix. Each
unplug/replug just gives the EC another chance to answer the UCSI command
correctly, which is why it eventually self-resolves. If it doesn't clear after
a few replugs, check `journalctl -k` for the same `possible UCSI driver bug N`
message to confirm it's this issue before looking elsewhere (e.g. a bad cable
or dock power brick).

## Periodic Monitor Flicker While Docked (Not Just on Connect)

### Symptoms

The external monitor briefly flashes while docked, well after the initial
connection has settled — not the one-time flash expected during DP-MST link
establishment (see below), but a recurring flicker during normal use.

### Cause

Confirmed hardware-level, not software: `journalctl -k -f` shows nothing at
all at the moment of the flash, even with DRM debug tracing enabled
(`echo 0x1e | sudo tee /sys/module/drm/parameters/debug`, which logs every
atomic commit including routine cursor-blink plane updates). No DRM, UCSI,
USB, or Thunderbolt event of any kind coincides with the flicker.

A USB device reset on the dock (e.g. `usb 5-2.1.3: reset high-speed USB
device ... using xhci_hcd`, a Logitech C920 webcam autosuspend/resume
failure) was initially suspected as a plausible mechanism — a reset on the
dock's shared hub could in theory disturb the Thunderbolt link carrying the
DP tunnel — but this did **not** correlate with an actual observed flash and
was ruled out.

Because nothing is observable at the OS level, the cause is downstream of
anything Linux can see or fix: most likely marginal DP-MST cable/connector
signal integrity, the monitor's own firmware doing periodic internal
recalibration, or power noise on the dock. Don't spend time re-investigating
this from `dmesg`/`journalctl` — that path has been exhausted.

### Fix

None available from the OS side. To narrow it down further, isolate
physically: try a different DP cable/port on the dock, or test the monitor
on a different input source.

## External Monitor Not Detected (Thunderbolt Dock)

The ThinkPad X1 uses a Thunderbolt 3 dock (Lenovo ThinkPad TB3 Dock) with DisplayPort
tunneling through Thunderbolt. After a reboot or unexpected shutdown, the DP tunnel
may fail to establish, causing the external monitor to not appear in `xrandr`.

### Symptoms

- `xrandr` shows only `eDP-1` connected; `DP-1`, `DP-2`, `HDMI-1` all disconnected
- No `DP-X-Y` (MST sub-connector) entries appear
- `~/scripts/setup-displays.sh` logs `no external MST output detected; exiting`

The script exiting like that is a *symptom*, not the fault — there is no output
for it to configure. Don't debug the script.

Two things that look damning but are **not** diagnostic on their own:

- `dmesg | grep thunderbolt` showing `DP: not active, tearing down`. This also
  appears on boots where the monitor works fine (it fired repeatedly on
  2026-07-30, and the external display came up normally through 2026-08-27).
  It's the kernel reaping an idle tunnel. `DP tunnel activation failed,
  aborting` is the message that actually indicates a failed attempt — and its
  *absence* means no attempt was made at all.
- A `boltctl` link rate of `20 Gb/s = 2 lanes * 10 Gb/s`. That is this dock's
  normal negotiated rate, not a degraded one, and it carries 3840x1600@60 with
  room to spare. Don't go replacing Thunderbolt cables over it.

### Fix (try in order)

**Step 1: Reseat the Thunderbolt cable**

Unplug the Thunderbolt/USB-C cable from the laptop side, wait 5 seconds, plug it
back in. Then check:

```sh
xrandr --query | grep "^DP"
```

If a `DP-X-Y connected` line appears, run:

```sh
~/scripts/setup-displays.sh
```

**Step 2: Rebind the Thunderbolt PCI controller**

Run the recovery helper from a terminal in the graphical session:

```sh
~/scripts/recover-external-display.sh
```

It finds the NHI controller hosting the dock, asks for confirmation and `sudo`,
rebinds that controller, waits for the MST output, and then runs
`setup-displays.sh`. Dock USB, ethernet, and audio disconnect for a few seconds.

The manual equivalent is below. Rebind at the **PCI** level, against the NHI
controllers. There is no
`/sys/bus/thunderbolt/drivers/thunderbolt/unbind` — the thunderbolt bus
registers no named driver, so `/sys/bus/thunderbolt/drivers/` is empty and any
unbind path under it fails with `No such file or directory`. (The older
`/sys/bus/thunderbolt/devices/0-0/rescan` file is likewise gone as of 6.19.)

This tears down every dock tunnel for a few seconds — USB, ethernet and audio
on the dock re-enumerate. Don't run it if your only keyboard or mouse is
attached to the dock.

```sh
echo 0000:00:0d.2 | sudo tee /sys/bus/pci/drivers/thunderbolt/unbind
sleep 3
echo 0000:00:0d.2 | sudo tee /sys/bus/pci/drivers/thunderbolt/bind
sleep 5
xrandr --query | grep "^DP"
```

If a connected display appears, run `~/scripts/setup-displays.sh`.

`0000:00:0d.2` is domain0's NHI; `0000:00:0d.3` is domain1. Confirm both with
`ls /sys/bus/pci/drivers/thunderbolt/`. Which domain the dock landed on varies
between plug events, so if `0d.2` alone doesn't bring the tunnel back, repeat
against `0d.3`.

Deauthorize/reauthorize (`echo 0` then `1` into
`/sys/bus/thunderbolt/devices/0-1/authorized`) looks like a lighter alternative
and the domain advertises support for it (`domain0/deauthorization` reads `1`),
but it did **not** rebuild the DP tunnel when tried on 2026-08-31. Go straight
to the PCI rebind.

**Step 3: Reload the xe (GPU) driver**

This briefly disrupts the internal display.

```sh
sudo modprobe -r xe && sudo modprobe xe
sleep 3
xrandr --query | grep "^DP"
```

Then run `~/scripts/setup-displays.sh` if the display appeared.

**Step 4: Full power cycle the dock**

Unplug the dock's power supply, wait 10 seconds, reconnect power, then reconnect
the Thunderbolt cable. Check with `xrandr` as above.

**Step 5: Reboot**

If nothing else works:

```sh
sudo reboot
```

### Diagnostics

Useful commands when debugging:

```sh
# Check Thunderbolt device status
boltctl list

# Check DP tunnel status
sudo dmesg | grep -i "thunderbolt.*DP"

# Check DRM connector status
cat /sys/class/drm/*/status

# Check kernel display messages
journalctl -b 0 -k | grep -iE "drm|xe|display|hdmi|dp-|connector"

# Full xrandr state
xrandr --verbose

# Negotiated link rate (20 Gb/s = 2 lanes * 10 Gb/s is normal here)
cat /sys/bus/thunderbolt/devices/0-1/rx_speed /sys/bus/thunderbolt/devices/0-1/rx_lanes

# Rule out a kernel update before blaming one — compare across boots
journalctl --list-boots
for b in 0 -1 -2; do journalctl -b $b -k -o cat | grep -m1 "Linux version"; done
```

Before assuming a kernel regression, run that last loop. On 2026-08-31 the
external display stopped appearing and a kernel update was the obvious suspect,
but boots -3 through 0 were all `6.19.14-100.fc42` — the same kernel the
monitor had been working on since May. The fault was a wedged DP tunnel, fixed
by Step 2.

## Unexpected Shutdown Instead of Suspend

### Cause

When the lid is closed, the system attempts to hibernate. Hibernation is blocked
by kernel lockdown (Secure Boot), so systemd falls back to **powering off**.

### Fix

1. Install the logind override (prevents hibernate on lid close):

   ```sh
   ./files/scripts/install_logind_lid_policy.sh
   ```

2. Fix xfce4-power-manager actions (changes hibernate/shutdown to suspend):

   ```sh
   ./files/scripts/configure_xfce_power.sh
   ```

3. Verify:

   ```sh
   # Should show "suspend"
   busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
     org.freedesktop.login1.Manager HandleLidSwitch

   # Should show lid-action values of 1 (suspend), not 4 (shutdown)
   xfconf-query -c xfce4-power-manager -l -v | grep lid
   ```

## Guix Reconfigure Fails Until SELinux Is Set Permissive

### Symptoms

`guix home reconfigure` (or any build) fails under enforcing mode and succeeds
after `sudo setenforce 0`. Setting the policy up per the Guix manual fixes it
for a while, then it breaks again.

### Cause

`semodule -i` takes a **one-time snapshot** of the policy Guix ships at
`/var/guix/profiles/per-user/root/current-guix/share/selinux/guix-daemon.cil`.
Each Guix release adds rules to that file. When root runs `guix pull`, the
daemon moves forward but the loaded module does not, so the newer daemon
performs operations the older policy never allowed. That is the recurrence:
the policy is drifting behind the binary it confines, one `guix pull` at a time.

Confirm the drift by diffing shipped against loaded:

```sh
# shipped
grep -n 'fs_t' /var/guix/profiles/per-user/root/current-guix/share/selinux/guix-daemon.cil
# loaded
sesearch -A -s guix_daemon.guix_daemon_t -t fs_t -c filesystem
```

A rule present in the first and absent from the second means the module is
stale, **not** that upstream is missing a rule.

### Fix

```sh
./scripts/install_selinux_policy.sh
sudo setenforce 1
```

The script reinstalls upstream's policy plus
`files/etc/selinux/guix-daemon-local.cil` (rules upstream genuinely lacks),
restores file contexts, and stamps a checksum of both inputs at
`/var/lib/misc/guix-selinux-policy.stamp`. `reconfigure.sh` and
`update-channels.sh` call it first, so drift gets corrected before the build
that would have tripped over it. Re-run it manually after
`sudo -i guix pull`.

### Diagnosing a new denial

Set permissive so denials are logged rather than blocking, reproduce, then
read the log:

```sh
sudo setenforce 0
./scripts/reconfigure.sh
sudo ausearch -m AVC,USER_AVC -ts recent | audit2allow -w
sudo setenforce 1
```

Check the shipped `.cil` first. Only if the rule is absent there does it belong
in `guix-daemon-local.cil` — hand-translated to CIL and commented with why.
Do not pipe `audit2allow -M` output straight into the policy; it grants
whatever happened to get logged.

### Label drift

Labels are separate from rules and rarely the problem — new store items inherit
`guix_store_content_t` from `/gnu/store` at creation. After a restore, disk
migration, or full-system relabel, fix them with:

```sh
./scripts/install_selinux_policy.sh --relabel-store
```

That relabels all of `/gnu/store`, which is slow, so it is opt-in.

## Bare `python3` Can't Import Guix Python Libraries

### Symptoms

Running a script directly (`python3 foo.py`, no venv active) fails with
`ModuleNotFoundError` for a package installed via the Guix manifest.

### Cause

By design, we do **not** export `PYTHONPATH` globally (it would shadow every
venv). Bare Guix `python3` therefore sees only stdlib, not profile
`site-packages`.

### Fix

Run project python inside a venv or `uv` env, not bare:

```sh
python3 -m venv .venv && source .venv/bin/activate
pip install <deps>          # or: uv pip install <deps>
python3 foo.py
```

If a script genuinely needs a Guix-installed lib without a venv, prefix that
one command only (don't re-add the global export):

```sh
PYTHONPATH="$GUIX_PYTHONPATH" python3 foo.py
```

Note: Guix python **apps** (`aws`, `ranger`, `meld`) should work without this —
their wrappers export `GUIX_PYTHONPATH` themselves. If one of them fails, see
the next section.

## Guix Python Apps Fail with `ModuleNotFoundError`

### Symptoms

`ranger` (or `meld`, `aws`, any Guix python application) aborts on launch:

```
File ".../ranger-1.9.4/bin/.ranger-real", line 36, in <module>
    import ranger
ModuleNotFoundError: No module named 'ranger'
```

but works with user site-packages disabled:

```sh
PYTHONNOUSERSITE=1 ranger --version   # succeeds
```

### Cause

Guix python apps are shell wrappers that export `GUIX_PYTHONPATH`. The
interpreter does not read that variable natively — Guix's own
`sitecustomize.py`, shipped in the interpreter's store `site-packages`, is
what converts it into `sys.path` entries.

Python imports **only the first** `sitecustomize` module found on `sys.path`,
and `~/.local/lib/python3.11/site-packages` comes *before* the store
`site-packages`. So a `sitecustomize.py` deployed into the user
site-packages silently disables `GUIX_PYTHONPATH` for every Guix python app.

### Fix

Never name a local hook `sitecustomize.py`. Use
`files/.local/lib/python3.11/site-packages/usercustomize.py` — Python imports
`usercustomize` right after `sitecustomize`, so Guix's path setup runs *and*
the local hook runs. Then `./scripts/reconfigure.sh`.

This is unrelated to the global `PYTHONPATH` export removal above;
re-adding that export would mask this bug while re-breaking venv isolation.
