# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository purpose

Personal dotfiles + Guix Home manifest for a Lenovo ThinkPad X1 Carbon running the Fedora 42 i3 Spin. The full initial-setup walkthrough lives in `README.md`; recurring fixes for this specific hardware (Thunderbolt dock, lid-close poweroff) live in `TROUBLESHOOTING.md`. Read those before changing anything power- or display-related.

## Core commands

- `./scripts/reconfigure.sh` — `guix home reconfigure config/home/home-configuration.scm`. Run this after editing the manifest or anything under `files/` (the dotfiles tree is deployed by Guix Home, not symlinked manually).
- `./scripts/update-channels.sh` — `guix pull` against `files/.config/guix/base-channels.scm`, then reconfigure, then snapshot the resolved channels to `files/.config/guix/channels.scm`. Rolls back the pull on reconfigure failure. Use this (not `reconfigure.sh`) when intentionally updating package versions.
- `~/scripts/install_keyd_config.sh` — re-run only when `files/etc/keyd/default.conf` or `files/etc/systemd/system/keyd.service` change, or when root's `keyd` install path moves. Installs keyd via `sudo -i guix install keyd` if root lacks it.
- `./scripts/install_logind_lid_policy.sh` — installs `files/etc/systemd/logind.conf.d/50-lid-switch.conf` into `/etc/`.
- `./scripts/install_memory_policy.sh` — installs the `user.slice` `MemoryHigh` throttle, the zram `vm.swappiness` override, the `kernel.sysrq` escape hatch, and the zram-generator sizing/algorithm config into `/etc/`. The first three apply without a reboot; the zram one needs a reboot by design. Re-run when any file under `files/etc/systemd/system/user.slice.d/`, `files/etc/sysctl.d/`, or `files/etc/systemd/zram-generator.conf` changes.
- `./scripts/install_selinux_policy.sh` — reinstalls the `guix-daemon` SELinux module (upstream's `.cil` from root's guix + `files/etc/selinux/guix-daemon-local.cil`). Idempotent, stamped by checksum, so it's a silent no-op when current; `reconfigure.sh` and `update-channels.sh` both call it first. Re-run manually after `sudo -i guix pull`.

There is no build/test/lint target — this is a config repo.

## Architecture

The repo has three deployment pathways, and which one applies depends on the file's location. Getting this wrong means a change looks deployed but isn't.

**1. Guix-managed user packages + env (`config/home/home-configuration.scm`)**
The single source of truth for: installed packages, `PATH`/env vars, bash aliases, which bashrc snippets to source, and XDG autostart entries. Edit the manifest, then `./scripts/reconfigure.sh`. The `(bashrc ...)` list enumerates which files under `files/.bash_config_files/` actually get sourced — adding a new `*.bashrc` file alone does nothing until it's listed there.

**2. User dotfiles tree (`files/` → `$HOME`)**
Deployed by `home-dotfiles-service-type` in the manifest (`(directories '("../../files"))`). Anything under `files/` lands at the corresponding path in `$HOME` after reconfigure. That means:
- `files/.config/i3/config` → `~/.config/i3/config`
- `files/scripts/lock.sh` → `~/scripts/lock.sh` (referenced directly from the i3 config as `~/scripts/...`)
- `files/bin/browser` → `~/bin/browser`

**3. System files staged in `files/etc/` (NOT auto-deployed)**
`files/etc/` is a *source tree* for system-level config that requires `sudo install` via an explicit installer script. Guix Home does not touch `/etc`. Editing a file under `files/etc/` has zero effect until its installer is re-run (`install_keyd_config.sh`, `install_logind_lid_policy.sh`, `install_memory_policy.sh`, `install_selinux_policy.sh`). Treat these like a Makefile with manual targets. (`files/etc/selinux/guix-daemon-local.cil` is the one exception to the "copied into `/etc`" pattern — `semodule -i` loads it into the policy store instead.)

Autostart `.desktop` entries (flameshot shortcuts, XFCE power config) are generated inline in the manifest via `plain-file` and registered through `home-xdg-configuration-files-service-type`, not stored as files in the tree. To change them, edit the `define` near the top of `home-configuration.scm`.

`scripts/` (top-level) holds one-shot host-setup helpers that are run directly from the repo. `files/scripts/` holds scripts that get deployed to `~/scripts/` and are invoked at runtime from `i3/config` and autostart `.desktop` entries. Don't confuse the two — moving a script between them changes when and how it runs.

## Non-obvious constraints

- **Lid/sleep/hibernate button actions must be `1` (suspend).** Values `3` (hibernate) or `4` (shutdown) cause the machine to poweroff instead of suspend, because hibernate is blocked by kernel lockdown under Secure Boot and systemd falls back to poweroff. `configure_xfce_power.sh` enforces this on every login; `50-lid-switch.conf` enforces it at the logind level. Do not "simplify" either.
- **`configure_xfce_power.sh`'s `performance` AC profile silently sets `vm.swappiness=10`.** The chain is non-obvious: `profile-on-ac = performance` → power-profiles-daemon → `tuned-ppd` → `/etc/tuned/ppd.conf` maps `performance` to tuned's `throughput-performance` profile, which sets `vm.swappiness=10`. That is a *server* value assuming disk swap; swap here is zram-only, so at 10 the kernel discards page cache and re-reads from NVMe instead of compressing anon pages. `90-zram-swappiness.conf` overrides it back to 180 and wins because `tuned-main.conf` sets `reapply_sysctl=1`. Don't "fix" this by changing the XFCE profile — `performance` on AC is wanted for CPU scaling; only the swappiness side-effect is wrong.
- **A zram device at ~100% is normal, not a symptom.** `vm.swappiness=180` exists precisely to push cold anon pages into zram, so the device fills over a long uptime and stays full. Before treating it as a fault, check `zramctl`'s `TOTAL` (real RAM cost, ~3.5x smaller than `DATA` on zstd — measured 3.52x Nov 2026), `/proc/pressure/memory` `full avg10`, and `free -h` `available`. Low pressure plus healthy `available` means the system is working as designed. The genuine cost of a pinned-full device is lost *headroom* — no free swap means reclaim skips compression and goes straight to page-cache eviction then OOM. `zram-size = ram / 2` was meant to address that but only buys time: the 15.41G device was itself pinned full after 7 days of uptime, so a full device is the steady state at any size, and `MemoryMax` on `user.slice` is the real backstop. Don't "fix" it by lowering swappiness; that re-breaks the thing `90-zram-swappiness.conf` documents.
- **`MemoryHigh` on `user.slice` is a brake, not a backstop — it can livelock the session.** It throttles and stalls; it never kills. If the slice hits the ceiling while zram has no headroom, reclaim makes no progress, every user process parks in throttle sleep, and the global OOM killer is never invoked because the cgroup absorbed the pressure. `system.slice` is unaffected, so the journal looks perfectly healthy throughout — no OOM kill, no `systemd-oomd` action, no hung-task warning — which makes the postmortem misleading. This is what froze the box on Nov 16 2026; see README "Memory pressure policy". Two independent guards now exist: `MemoryMax=23G` in the same drop-in, so the kernel kills rather than stalling forever, and `91-sysrq.conf` (`kernel.sysrq=244`) so `Alt+SysRq+F` can break a deadlock manually. Don't remove either on the grounds that the other exists. Both `MemoryHigh` and `MemoryMax` are derived from a measured budget documented in the drop-in itself — don't retune them from intuition; check `/sys/fs/cgroup/user.slice/memory.events` and redo the arithmetic.
- **Do not resize zram by scripting `swapoff`/`swapon`.** `swapoff` faults the entire compressed device back into RAM in one go (several GB), which is the exact stall the memory policy exists to prevent. `install_memory_policy.sh` intentionally leaves the zram change for the next boot; keep it that way.
- **`/tmp` is tmpfs, i.e. RAM.** Build and test scratch directories left there are not free — they count against memory and get pushed into zram under pressure. `systemd-tmpfiles` cleans at 10d, but only when *atime, mtime and ctime* are all older than the threshold, so anything that walks `/tmp` (`du`, `find`, a backup job) resets the clock and keeps stale data resident.
- **The SELinux fix is a *refresh*, not a bigger ruleset.** Guix's shipped `guix-daemon.cil` gains rules every release; `semodule -i` snapshots it once, so the loaded module drifts behind the daemon after each root `guix pull` and builds start failing under enforcing. Before adding anything to `guix-daemon-local.cil`, check the shipped `.cil` (`grep`) against the loaded policy (`sesearch -A -s guix_daemon.guix_daemon_t ...`) — if the rule exists upstream, the answer is to re-run the installer. Never paste `audit2allow -M` output in wholesale.
- **Do not add `python-pip` to the Guix manifest.** System-managed pip conflicts with user upgrades and breaks vendored dependencies. Use `uv` or `python -m venv` instead (see README).
- **`lock.sh` deliberately disables DPMS for a short grace window** (`LOCK_DPMS_GRACE_SECONDS`, default 15s) to avoid a DP-MST flash on the Thunderbolt dock, then restores the prior DPMS state. It also honors `XSS_SLEEP_LOCK_FD` when invoked by `xss-lock --transfer-sleep-lock`. Don't replace with a bare `i3lock` call.
- **Tailscale coexistence with Zscaler:** `start_tailscale.sh` stops `zstunnel`/`zsaservice` before `tailscale up`; `stop_tailscale.sh` does the reverse. Running `tailscale up` directly without stopping Zscaler will fail or route incorrectly.
- **`setup-displays.sh` is idempotent and logs to `~/.local/state/display-setup/`.** It's wired to i3 startup and `Mod+m`. For dock/external-monitor issues follow the ordered recovery steps in `TROUBLESHOOTING.md` before touching the script.
