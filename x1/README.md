# System setup
This setup is for a Lenovo ThinkPad X1 Carbon running Fedora i3 Spin (Fedora 42).

## packages/management
- notifications: `dunst`
- config: `lxappearance`, `xfce4-settings`, `xfce4-power-manager`
- bluetooth: `blueman-applet` (blueman)
- network: `nm-applet` (network-manager-applet)
- screenshot: `flameshot`
- lockscreen signal: `xset`
- program launcher: `dmenu`

## Install basic packages

### Install packages using native package manager (`dnf`)
- install `lxappearance` - configure system settings (like font size)
- Install `bolt` - kernel driver for thunderbolt
- Install power/settings management apps
- Install flatpak
- Install virtualization group
- SELinux analysis tools
- Cross-platform compilation/analysis tools for arm and aarch64
```
sudo dnf install -y lxappearance bolt blueman xfce4-settings xfce4-power-manager
sudo dnf install -y flatpak @virtualization setools-console
sudo dnf install -y binutils-aarch64-linux-gnu.x86_64 gcc-aarch64-linux-gnu.x86_64
sudo dnf install -y binutils-arm-linux-gnu.x86_64 gcc-arm-linux-gnu.x86_64
```
Install terraform
```
wget -O- https://rpm.releases.hashicorp.com/fedora/hashicorp.repo | sudo tee /etc/yum.repos.d/hashicorp.repo

# Check whether the repo is enabled
sudo dnf repolist | grep -i hashicorp

# Check whether terraform is visible in that repo
sudo dnf repoquery --repoid=hashicorp terraform
sudo dnf -y install terraform
```

### Install keyd (Guix on Fedora)
Apply dotfiles and install keyd config/service:
```
guix home reconfigure /home/dennis/.dotfiles/x1/config/home/home-configuration.scm
~/scripts/install_keyd_config.sh
sudo systemctl status keyd --no-pager
```

`~/scripts/install_keyd_config.sh` installs `keyd` via `sudo -i guix install keyd` if root does not already have it.

Run `~/scripts/install_keyd_config.sh` one time for initial setup, then rerun only when:
- `files/etc/keyd/default.conf` changes
- `files/etc/systemd/system/keyd.service` changes
- root's keyd install path changes (for example after reinstall)

### Power Management Configuration

XFCE Power Manager settings are automatically configured via `files/scripts/configure_xfce_power.sh` (runs at login).

**Managed settings:**
- `logind-handle-lid-switch: true` - Enables systemd logind to handle lid close events. This allows xss-lock to properly lock the screen with i3lock before suspend, preventing "screen lock failed" errors.
- `dpms-on-ac-sleep: 15` - Sleep display after 15 minutes on AC power
- `dpms-on-ac-off: 20` - Turn off display after 20 minutes on AC power
- `dpms-on-battery-sleep: 30` - Sleep display after 30 minutes on battery
- `dpms-on-battery-off: 40` - Turn off display after 40 minutes on battery
- `profile-on-ac: performance` - Use performance profile when plugged in. **Note:** this does more than CPU scaling. It routes through power-profiles-daemon and `tuned-ppd` to tuned's `throughput-performance` profile, which also sets `vm.swappiness=10` and `vm.dirty_ratio=40` — server values that are actively harmful on a zram-only laptop. `files/etc/sysctl.d/90-zram-swappiness.conf` overrides both; see "Memory pressure policy" below.
- `lid-action-on-ac: 1` (suspend) - Prevents hibernate attempt on lid close
- `lid-action-on-battery: 1` (suspend) - Same as above
- `sleep-button-action: 1` (suspend) - Prevents hibernate on sleep button
- `hibernate-button-action: 1` (suspend) - Prevents hibernate on hibernate button

**Important:** Lid/button actions must be set to `1` (suspend), not `3` (hibernate) or `4` (shutdown). Hibernate is blocked by kernel lockdown (Secure Boot), and the fallback is **poweroff**, causing unexpected shutdowns.

**Logind lid policy (system-level):**
- Install `files/etc/systemd/logind.conf.d/50-lid-switch.conf` to `/etc/systemd/logind.conf.d/` to suspend on lid close, but ignore lid events on AC power or when docked.
  - Helper: run `scripts/install_logind_lid_policy.sh` to install the drop-in and restart logind.

**Memory pressure policy (system-level):**

```
./scripts/install_memory_policy.sh
```

Installs four files:

- `files/etc/systemd/system/user.slice.d/50-memory-policy.conf` — `MemoryHigh=21G` plus `MemoryMax=23G` on `user.slice`. `MemoryHigh` is a *soft* ceiling: exceeding it throttles the allocating process and forces reclaim inside the slice rather than killing anything, so a runaway process gets slow instead of taking the desktop down with it. `MemoryMax` is the hard backstop that guarantees the throttle cannot livelock the session — see the livelock note below, and the file's own comment for how both numbers are derived. Applied immediately.
- `files/etc/sysctl.d/90-zram-swappiness.conf` — `vm.swappiness=180` and `vm.dirty_ratio=20`, undoing the server-oriented values the `performance` AC profile pulls in via tuned (see above). Applied immediately.
- `files/etc/sysctl.d/91-sysrq.conf` — `kernel.sysrq=244`, up from Fedora's stock `16` (sync only). Enables the full REISUB sequence, and in particular `Alt+SysRq+F` to invoke the OOM killer by hand. This is the escape hatch from a wedged session; see the livelock note below. Applied immediately.
- `files/etc/systemd/zram-generator.conf` — `zram-size = ram / 2` (~15.4G) and `compression-algorithm = zstd`, shadowing Fedora's stock `min(ram, 8192)` + lzo-rle. **Takes effect on the next boot only** — resizing a live zram device requires `swapoff`, which faults every swapped page back into RAM at once, so the installer deliberately does not do it for you.

**Run it once for initial setup, then only when one of those four files changes.** It is not needed per boot or per login: `/etc/systemd/system/`, `/etc/sysctl.d/` and `/etc/systemd/zram-generator.conf` persist, and systemd re-reads all of them at boot. This is unlike `install_selinux_policy.sh`, which must be re-run after each root `guix pull`.

**On "swap is almost full" (zram at ~100%):** usually not a fault. With `vm.swappiness=180` the kernel is *meant* to push cold anonymous pages into zram, so a full device is the expected steady state after a week or two of uptime. Check the real numbers before acting:

```
zramctl                  # TOTAL is the real RAM bill, not DISKSIZE
cat /proc/pressure/memory # full avg10 under ~10 means no thrashing
free -h                   # "available" is the number that matters
```

If `available` RAM is healthy and PSI is near zero, nothing is wrong — the compressed pages are cold and cheap (measured **3.52x with zstd**, so a full 15.0G of swap costs 4.3G of RAM; the earlier lzo-rle figure was 2.6x). What a pinned-full device *does* cost is headroom: with no free swap the kernel's cheap reclaim target is gone, and the next spike skips compression and goes to dropping page cache, then OOM. The `ram / 2` sizing above was meant to buy that headroom back, and only partly does: measured at 7 days uptime on Nov 23 2026, the 15.41G device was also pinned full (1.8 MiB free), so doubling it bought time, not a permanent reserve. Treat a full device as the expected state and rely on `MemoryMax` as the actual backstop. To find the hog: `for f in /proc/[0-9]*/status; do awk '/^Name:/{n=$2} /^VmSwap:/{if($2>0) print n, $2}' "$f"; done | awk '{s[$1]+=$2} END {for (k in s) print s[k]/1024" MB", k}' | sort -rn | head`. In practice it is Brave; restarting it reclaims most of the device. Measured Nov 23 2026, before and after a restart: `user.slice` resident 18.2G → 10.6G, free swap 700K → 14.4G. Note that resident charge *falls* when swap frees up — anon pages that could not compress out while the device was full were being held resident, so a full device inflates `memory.current` as well as costing headroom.

Background: `systemd-oomd` is running but monitors nothing, because every slice is left at `ManagedOOM*=auto` and `systemd-oomd-defaults` is not installed on the i3 spin. Installing that package would not help much either — its drop-ins cover `system.slice` and the user manager's `app.slice`, whereas anything launched from a terminal under i3 lives in `user.slice/user-1000.slice/session-N.scope`.

**`MemoryHigh` can livelock the session (Nov 16 2026)** — this is why `MemoryMax` is now set alongside it. `MemoryHigh` throttles and stalls; it never kills. If `user.slice` reaches the ceiling while zram has no free headroom, reclaim inside the slice makes no progress, every process in the session parks there, and because the cgroup absorbs the pressure the global OOM killer is never invoked. Nothing ends the deadlock on its own.

What that looks like, and how to recognise it after the fact: the session is frozen but `system.slice` is unaffected, so the journal keeps logging cron, NetworkManager and sssd normally — and contains **no** OOM kill, no `systemd-oomd` action, no hung-task warning. The giveaway is a long gap with zero writes to `/home` while `/var/log` keeps ticking:

```
find /home/$USER -xdev -newermt "<start>" ! -newermt "<end>" | wc -l   # 0 = session made no progress
journalctl -b -1 -S "<start>"                                          # system services fine throughout
```

In the Nov 16 case the trigger was a vim predating the `01714d5` gutentags fix, still alive on a 66-day uptime, re-indexing a 4.7G / 18.5M-tag file into a repo root on every write. Writes to `/home` stopped at 12:22; the journal ran clean until the power was cut at 14:26. Everything written after 12:22 was lost, because no btrfs transaction committed once writeback stalled.

Recovery is `Alt+SysRq+F` (needs `91-sysrq.conf` above), repeated if necessary, to make the kernel pick an OOM victim; failing that REISUB for a clean shutdown. Neither was available during the incident — `kernel.sysrq` was at Fedora's stock `16`, so a hard power-down was the only option.

Two things now guard against a repeat, and they are independent: `MemoryMax=23G` makes the kernel kill inside the slice rather than stall forever, and `kernel.sysrq=244` gives a manual way out if it stalls anyway. Don't remove one on the grounds that the other exists. A userspace killer (`earlyoom`) remains the option if `MemoryMax` turns out to fire too late; it acts on free RAM rather than a cgroup limit, so it is unaffected by the i3 session-scope problem noted above. To check whether either is doing anything:

```
cat /sys/fs/cgroup/user.slice/memory.events   # high = throttle entries, max/oom_kill = backstop fired
```

A `high` count that climbs during ordinary work means `MemoryHigh` is set too low; `oom_kill` above zero means the backstop did its job.

**Troubleshooting:** See `TROUBLESHOOTING.md` for external monitor and unexpected shutdown issues.

**Other settings** (configured manually via GUI, not managed by script):
- Brightness levels, button actions, etc. can be adjusted using `xfce4-power-manager-settings` GUI

### Firmware updates

Use `fwupdmgr` to check LVFS for laptop, dock, SSD, and Secure Boot firmware:

```bash
# Show installed firmware and device IDs
fwupdmgr get-devices

# Refresh signed metadata and list applicable updates
sudo fwupdmgr refresh --force
fwupdmgr get-updates

# Install the offered updates and follow any reboot instructions
sudo fwupdmgr update
```

Before updating system, USB-C Power Delivery, or dock firmware, connect a known-stable
power source and verify that the laptop actually sees AC power:

```bash
cat /sys/class/power_supply/AC/online  # must print 1
cat /sys/class/power_supply/BAT0/status
```

Because this machine's Thunderbolt dock has occasionally provided data without power,
prefer the direct Lenovo USB-C charger for firmware updates. Do not disconnect power or
the dock, suspend the laptop, or force a shutdown while an update is in progress.

### Mount and unmount the MyDrive USB stick

The `mount-usb` helper uses the stick's filesystem UUID, so it remains reliable
when Linux assigns a device name other than `/dev/sda`:

```bash
mount-usb
unmount-usb
```

UDisks mounts it below `/run/media/$USER/`. The helper does not need `sudo` and
prints the existing state when no change is needed. Both commands accept an
explicit device path or UUID for another filesystem:

```bash
mount-usb /dev/sdb1
unmount-usb 0123-4567
```

### Install obsidian, yubikey authenticator.
```
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install flathub md.obsidian.Obsidian
flatpak install com.yubico.yubioath
```

### Fix graphics for second monitor
1. Remove nomodeset if it exists
```
sudo grubby --update-kernel=ALL --remove-args="nomodeset"
```

2. Add `force_probe` for Lunar Lake GPU
```
sudo grubby --update-kernel=ALL --args="i915.force_probe=64a0 xe.force_probe=64a0"
sudo reboot
```

### adjust lightdm font/size
adding the following to `/etc/lightdm/lightdm-gtk-greeter.conf`
```
[greeter]
font-name = Sans 18
xft-dpi = 120
```

### Then restart the service
```
sudo systemctl restart lightdm
```

### remove `plymouth` for text-based boot/luks prompt (needed for my new thinkpad)
1. Remove Plymouth package completely
```
sudo dnf remove plymouth plymouth-*
```

2. Update `GRUB_CMDLINE_LINUX`:
    - remove these parameters:
        - `rhgb`
        - `quiet`
    - add this parameter:
        - `rd.luks.options=none`

_note: No need for `plymouth.enable=0` since Plymouth is gone._

3. Regenerate GRUB config.
```
sudo grub2-mkconfig -o /boot/grub2/grub.cfg
```

4. Regenerate initramfs without Plymouth.
```
sudo dracut -f
```

### Install uv, brave browser, and ghcup (Haskell toolchain)
```
curl -LsSf https://astral.sh/uv/install.sh | sh
curl -fsS https://dl.brave.com/install.sh | sh
curl --proto '=https' --tlsv1.2 -sSf https://get-ghcup.haskell.org | BOOTSTRAP_HASKELL_NONINTERACTIVE=1 BOOTSTRAP_HASKELL_INSTALL_STACK=1 sh
```

ghcup installs GHC, Stack, and cabal into `~/.ghcup/`. The manifest adds `~/.ghcup/bin` to `$PATH`. To manage versions later: `ghcup tui`.

_Change startup for brave to increase font size with the `--force-device-scale-factor=2` parameter. We currently do this with a wrapper script: `~/bin/browser`._

### Python Environment Management

**Do NOT install `python-pip` via Guix.** System-managed pip conflicts with user upgrades and breaks vendored dependencies.

Instead, use one of these approaches:

1. **uv** (recommended, already installed):
   ```bash
   uv venv my-project
   source my-project/bin/activate
   uv pip install <packages>
   ```

2. **Python's built-in venv**:
   ```bash
   python -m venv my-env
   source my-env/bin/activate
   pip install <packages>  # pip included automatically
   ```

Both methods create isolated environments with their own pip installation.

### Secrets (OAuth tokens, API keys)

Secrets live in `~/.config/secrets/env` (mode `600`), **outside this repo** — `files/` is git-tracked and copied into the world-readable `/gnu/store`. `files/.bash_config_files/secrets.bashrc` sources that file with `set -a`, so add one plain line per secret and no `export` is needed:

```bash
echo 'MY_TOKEN=xxx' >> ~/.config/secrets/env
exec bash   # or open a new terminal
```

New secrets need no reconfigure — only the loader is Guix-managed.

### Ghidra

Ghidra is installed manually under `/opt/ghidra_<version>_PUBLIC` (referenced as `GHIDRA_INSTALL_DIR` in the manifest). On first launch — and again whenever `update-channels.sh` bumps `openjdk` — Ghidra prompts:

```
JDK 21+ (64-bit) could not be found and must be manually chosen!
```

This is not a misconfiguration. Ghidra's launcher (`support/launch.sh`) uses `java` from `$PATH` only to bootstrap `LaunchSupport.jar`; the actual JDK selection is done inside `LaunchSupport`, which only reads its cached choice and `support/launch.properties` — it ignores `$PATH` and `$JAVA_HOME`.

When prompted, paste the JDK home from the active Guix profile:

```
readlink -f ~/.guix-home/profile/bin/java | xargs dirname | xargs dirname
```

(produces something like `/gnu/store/<hash>-openjdk-23.0.2`). Ghidra caches the selection in `~/.config/ghidra/.ghidra_<ver>_PUBLIC/.launch.properties` until the next openjdk store-path change invalidates it.

### install guix
```
wget 'https://git.savannah.gnu.org/gitweb/?p=guix.git;a=blob_plain;f=etc/guix-install.sh;hb=HEAD'
chmod +x guix-install.sh
sudo ./guix-install.sh
```

### set up selinux policy for guix
`https://guix.gnu.org/manual/devel/en/html_node/SELinux-Support.html`


### Configure network access for guix daemon/container

### Set up virtualization
`https://docs.fedoraproject.org/en-US/quick-docs/virtualization-getting-started/\#\_enabling\_hardware\_virtualization\_support`

### fix boot legibility
1. Change GRUB to make the GRUB menu legible. First, generate a font:
```
sudo grub2-mkfont --output=/boot/grub2/fonts/DejaVuSansMono32.pf2 \
  --size=32 /usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono.ttf
```

2. Then edit /etc/default/grub to include the following.
```
GRUB_TERMINAL_OUTPUT="gfxterm"
GRUB_FONT=/boot/grub2/fonts/DejaVuSansMono32.pf2
```

3. Then run:
```
sudo grub2-mkconfig -o /boot/grub2/grub.cfg
```

4. Edit `/etc/vconsole.conf` to change the font (controls boot logs and LUKS prompt after GRUB). Change the font line to:
```
FONT=latarcyrheb-sun32
```

5. Then regenerate the `initramfs` so the font is available during early boot:
```
sudo dracut -f
```

6. Reboot to verify that everything worked.

# System Maintenance
## Guix package updates
The base channel descriptions we use are described in `files/.config/guix/base-channels.scm`. Every time we update, we pin the current snapshot in `files/.config/guix/channels.scm`. We do this automatically with `scripts/update-channels.sh`. If the update succeeds with all of our packages, the `channels.scm` file is updated. Otherwise, we revert and stay at the current snapshot.

# Troubleshooting

## Distorted audio through laptop speakers
PipeWire can occasionally enter a degraded state that causes audio to sound choppy or distorted (rapid cutting in and out). Restart PipeWire to fix it:
```
systemctl --user restart pipewire
```
