;; This "home-environment" file can be passed to 'guix home reconfigure'
;; to reproduce the content of your profile.  This is "symbolic": it only
;; specifies package names.  To reproduce the exact same profile, you also
;; need to capture the channels being used, as returned by "guix describe".
;; See the "Replicating Guix" section in the manual.

(add-to-load-path (dirname (current-filename)))

(use-modules (gnu home)
             (gnu packages)
             (gnu packages gcc)
             (gnu services)
             (guix gexp)
             (gnu home services)
             (gnu home services dotfiles)
             (gnu home services shells)
             (gnu home services xdg)
             (packages nerd-fonts))

(define flameshot-shortcuts-desktop
  (plain-file
   "set-flameshot-shortcuts.desktop"
   (string-append
    "[Desktop Entry]\n"
    "Type=Application\n"
    "Version=1.0\n"
    "Name=Set Flameshot Shortcuts\n"
    "Comment=Ensure PrintScreen bindings target Flameshot.\n"
    "Exec=sh -c '$HOME/scripts/set_flameshot_shortcuts.sh'\n"
    "X-GNOME-Autostart-enabled=true\n")))

(define xfce-power-config-desktop
  (plain-file
   "configure-xfce-power.desktop"
   (string-append
    "[Desktop Entry]\n"
    "Type=Application\n"
    "Version=1.0\n"
    "Name=Configure XFCE Power Manager\n"
    "Comment=Set XFCE Power Manager settings for logind lid handling.\n"
    "Exec=sh -c '$HOME/scripts/configure_xfce_power.sh'\n"
    "X-GNOME-Autostart-enabled=true\n")))

(define bash-config-dir
  (string-append (dirname (current-filename)) "/../../files/.bash_config_files/"))

(home-environment
  ;; Below is the list of packages that will show up in your
  ;; Home profile, under ~/.guix-home/profile.
  (packages (append
              (list font-dejavu-sans-mono-nerd

                    ;; libgcc_s.so.1 (+ libstdc++, libgomp, libatomic) into
                    ;; profile/lib, which LD_LIBRARY_PATH already points at.
                    ;; The gcc packages are hidden, so there is no "gcc:lib"
                    ;; specification -- it must be referenced from Scheme.
                    ;; Deliberately NOT "gcc-toolchain": that ships bin/gcc,
                    ;; bin/ld & co and shadows the host toolchain (see the
                    ;; rust note below). The "lib" output has no bin/.
                    ;; gcc-15, not the default gcc-14: profile/lib is on
                    ;; LD_LIBRARY_PATH, so its libstdc++ wins over Fedora's
                    ;; for every host binary too. gcc-14 tops out at
                    ;; GLIBCXX_3.4.33 and would break Fedora 42 C++ binaries
                    ;; that need 3.4.34; gcc-15 matches Fedora's gcc.
                    (list gcc-15 "lib"))
              (specifications->packages (list "meld"

                        "alacritty"

                        ;; uncomment to try with guix container
                        ;; "diffutils"
                        ;; "coreutils"
                        ;; "bash"

                        ;; blaze/flint
                        "lmdb"

                        ;; git stuff
                        "git"
                        "git-lfs"
                        "git-filter-repo"

                        ;; android stuff
                        "git-repo"

                        ;; RS BBN access
                        "keepassxc"

                        "imhex"
                        "imhex-pattern-language"
                        "binwalk"
                        "qemu"

                        "simple-scan"
                        "sane-airscan"
                        "sane-backends"

                        "remmina"  ;; VNC
                        "awscli"    ;; AWS CLI tool
                        "ranger"
                        "okular" ;; PDF viewer (used by ranger/rifle)
                        "util-linux"
                        "gdb-multiarch"
                        "bat"
                        "clang"
                        "llvm"
                        "shellcheck"

                        ;; Rust toolchain. Single multi-output package; each
                        ;; output must be listed separately or its binaries
                        ;; never land in the profile.
                        ;; NOTE: rustc links via `cc`, which resolves to
                        ;; Fedora's /usr/bin/cc. Add "gcc-toolchain" only if
                        ;; linking breaks -- it shadows /usr/bin/gcc for every
                        ;; other native build on this host (python wheels, etc).
                        "rust"           ;; rustc, rustdoc
                        "rust:cargo"     ;; cargo
                        "rust:tools"     ;; clippy, rustfmt
                        "rust:rust-src"  ;; std sources for rust-analyzer
                        "rust-analyzer"

                        "cloc"      ;; lines of code
                        "strace"
                        "tree"
                        "nmap"
                        "flameshot"
                        "imagemagick"
                        "cifs-utils"
                        "node"
                        "openjdk@23.0.2:jdk"
                        "gradle"
                        "gnupg"
                        "direnv"
                        "cmake"
                        "texlive"
                        "xss-lock"
                        "pasystray"
                        "fontconfig"
                        "slirp4netns"
                        "tk"
                        "python"
                        "python-virtualenv"
                        "python-packaging"
                        "python-pytest"
                        "texlive-inconsolata-nerd-font"
                        "universal-ctags"
                        "curl"
                        "nss-certs"
                        "simg2img"
                        "opam"
                        "vim-full"
                        "bat"
                        "inotify-tools"
                        "xclip"
                        "xdotool" ;; X11 input automation (used by i3 Mod+Shift+v paste)
                        "make"
                        "file"
                        "libbsd"
                        "libtool"
                        "libffi"
                        "xz"
                        "ncurses-with-tinfo"
                        "sqlite"
                        "readline"
                        "file"
                        "bzip2"
                        "lbzip2"
                        "zlib"
                        "lzlib"
                        "openssl"
                        "pkg-config"
                        "libxcrypt"
                        "glibc-locales"))))

  ;; Below is the list of Home services.  To search for available
  ;; services, run 'guix home search KEYWORD' in a terminal.
  (services (list (simple-service 'custom-env-vars
                                  home-environment-variables-service-type
                                  (append '(("PATH" . "/var/lib/flatpak/exports/bin:$PATH")
                                            ("PATH" . "$HOME/.local/share/flatpak/exports/bin:$PATH")

                                            ;; Android tools installed with Android Studio.
                                            ("PATH" . "$HOME/Android/Sdk/build-tools/36.1.0:$PATH")
                                            ("PATH" . "$HOME/Android/Sdk/platform-tools/:$PATH")

                                            ;; Ghidra
                                            ("PATH" . "/opt/ghidra_12.0.4_PUBLIC:$PATH")

                                            ("PATH" . "$HOME/.ghcup/bin:$PATH")
                                            ("PATH" . "$HOME/.local/bin:$PATH")
                                            ("PATH" . "$HOME/.npm-global/bin:$PATH")
                                            ("PATH" . "$HOME/bin:$PATH"))

                                          '(("GHIDRA_INSTALL_DIR" . "/opt/ghidra_12.0.4_PUBLIC")

                                            ;; Android
                                            ("SCRCPY_PATH" .  "/home/dennis/data/tools/scrcpy-linux-x86_64-v3.3.3")
                                            ("ANDROID_SDK_ROOT" .  "/home/dennis/Android/Sdk")

                                            ;; npm global install prefix (so `npm install -g` works without sudo).
                                            ("npm_config_prefix" . "$HOME/.npm-global")

                                            ;; NOTE: do NOT re-export GUIX_PYTHONPATH into PYTHONPATH.
                                            ;; It shadows every venv/uv env with Guix profile libs.
                                            ;; See TROUBLESHOOTING.md "Bare python3 Can't Import
                                            ;; Guix Python Libraries".

                                            ;; Guix Home sets LIBRARY_PATH but not LD_LIBRARY_PATH;
                                            ;; non-Guix binaries (ghcup, stack) need it at runtime.
                                            ("LD_LIBRARY_PATH" . "$HOME/.guix-home/profile/lib${LD_LIBRARY_PATH:+:}$LD_LIBRARY_PATH"))

                                            ;; for just-every/code - open source fork of codex cli
                                            ;; We change the default since VS Code already uses ~/.code
                                            ;;("CODE_HOME" . "$HOME/.every-code"))

                                          '(("EDITOR" . "vim")
                                            ("VISUAL" . "vim")
                                            ("HISTSIZE" . "10000")
                                            ;; don't put lines starting with space in the history.
                                            ;; See bash(1) for more options
                                            ("HISTCONTROL" . "ignorespace"))
                                          '(("XCURSOR_PATH" . "$HOME/.guix-home/profile/share/icons:/usr/share/icons:$HOME/.icons")
                                            ("XCURSOR_SIZE" . "48")
                                            ("XCURSOR_THEME" . "Adwaita")
                                            ("GDK_DPI_SCALE" . "1.25")
                                            ("TERMINAL" . "alacritty"))))
                  (service home-bash-service-type
                           (home-bash-configuration
                            (aliases '(
                                       ("every-code" . "npx -y @just-every/code")
                                       ("l" . "ls -CF")
                                       ("la" . "ls -A")
                                       ("ll" . "ls -alF")))
                            (bashrc
                              (list (local-file (string-append bash-config-dir "base.bashrc"))
                                    (local-file (string-append bash-config-dir "bash-prompt.bashrc"))
                                    (local-file (string-append bash-config-dir "conda.bashrc"))
                                    (local-file (string-append bash-config-dir "direnv.bashrc"))
                                    (local-file (string-append bash-config-dir "flatpak.bashrc"))
                                    (local-file (string-append bash-config-dir "ssh-agent.bashrc"))
                                    (local-file (string-append bash-config-dir "adb.bashrc"))
                                    (local-file (string-append bash-config-dir "uv.bashrc"))
                                    (local-file (string-append bash-config-dir "secrets.bashrc"))))
                            (bash-profile (list (local-file (string-append bash-config-dir "bash_profile.bashrc"))))
                            (bash-logout (list (local-file (string-append bash-config-dir "bash_logout.bashrc"))))))
                  (service home-dotfiles-service-type
                           (home-dotfiles-configuration
                            (directories '("../../files"))
                            ;; We are explicit with the excluded list to remove all the .git stuff.
                            (excluded '(".*~" ".*\\.swp"))))
                  (simple-service 'autostart-configs
                                  home-xdg-configuration-files-service-type
                                  (list
                                   `("autostart/set-flameshot-shortcuts.desktop"
                                     ,flameshot-shortcuts-desktop)
                                   `("autostart/configure-xfce-power.desktop"
                                     ,xfce-power-config-desktop)))
                  ;; Guix Home only copies *.desktop files; it never refreshes
                  ;; the XDG mimeinfo.cache. Without this, mime/scheme handlers
                  ;; declared in deployed .desktop files (e.g. ZSTray's zsa://
                  ;; scheme + application/x-zstray) don't resolve, and the
                  ;; browser shows "No Apps available" during Zscaler SAML auth.
                  ;; update-desktop-database is a Fedora system tool (not in the
                  ;; Guix profile), so reference it by absolute path and guard.
                  (simple-service 'refresh-desktop-database
                                  home-activation-service-type
                                  #~(let ((udd "/usr/bin/update-desktop-database")
                                          (dir (string-append (getenv "HOME")
                                                              "/.local/share/applications")))
                                      (when (and (file-exists? udd)
                                                 (file-exists? dir))
                                        (system* udd dir)))))))
