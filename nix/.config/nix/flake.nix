{
  description = "Zenful Darwin system flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:LnL7/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
    # home-manager.url = "github:nix-community/home-manager";
  };

  outputs = inputs@{ self, nix-darwin, nixpkgs, nix-homebrew, home-manager }:
    let
      system = "aarch64-darwin";
      # Every Mac this flake sets up, by its configuration's name: whose it is, and whether it is the
      # main Mac or a lab the main Mac drives over ssh. install.sh adds a new Mac here.
      machines = {
        mac = { user = "papu"; role = "main"; };
        papulab = { user = "papu"; role = "lab"; };
      };
      # The helper the herdr-app linear mod runs; built from the reviewed commit instead of the
      # mod's runtime download. Bump with the mod in herdr-app/.config/herdr-app/mods/linear.
      herdrLinear = nixpkgs.legacyPackages.${system}.buildGoModule {
        pname = "herdr-linear";
        version = "0.14.5";
        src = nixpkgs.legacyPackages.${system}.fetchFromGitHub {
          owner = "mrolafsson";
          repo = "herdr-linear";
          rev = "e674694d0df099be31f2d548c38538190f2c882a";
          hash = "sha256-a1VKcFd4goM3DYPgze/uN8PTg7jdxcEZDHTrk9BbZf4=";
        };
        vendorHash = "sha256-pWwEK8cdXCBWXgJTs/T4H1yRGq69Po7DxaVwekpdMwU=";
        env.CGO_ENABLED = 0;
        ldflags = [ "-s" "-w" ];
        # Its tests need a keychain and a herdr; upstream CI runs them.
        doCheck = false;
      };
      configuration = user: { pkgs, config, ... }: {

        system.primaryUser = user;
        nixpkgs.config.allowUnfree = true;

        # Enable zsh (or any other shell)
        programs.zsh.enable = true;

        # List packages installed in system profile. To search by name, run:
        # $ nix-env -qaP | grep wget
        environment =
          {
            systemPackages = with pkgs;
              [
                #apps
                spotify

                # Productivity terminal stuff
                git
                stow
                jq
                dasel # TOML/JSON conversion for declarative agent settings
                lazygit
                lazydocker
                rainfrog # Postgres TUI
                delta
                hunk # modem-dev/tap stopped at 0.17; nixpkgs tracks releases
                yazi
                glow
                fd
                ripgrep
                imagemagick
                neovim
                statix # nix linter LazyVim's nix extra runs via nvim-lint
                tmux
                tmux-sessionizer
                oh-my-posh
                fzf
                zoxide
                ffmpegthumbnailer
                ffmpeg
                p7zip
                poppler
                btop
                carapace
                posting
                gh
                gh-dash
                atuin
                herdrLinear
                bun
                cloudflared
                codex

                # dev SDKs
                python3
                uv
                go
                chafa
                rustc
                cargo
                rustfmt
                clippy
                rust-analyzer
                jdk25
                zig
                dotnet-sdk_10

                # mobile dev
                android-tools # adb, fastboot

                # cloud tools
                (google-cloud-sdk.withExtraComponents [
                  google-cloud-sdk.components.gke-gcloud-auth-plugin
                ])
                minikube
                kubectl
                kubernetes-helm
                kustomize

                # mac setup
                pam-reattach
              ];
            etc."pam.d/sudo_local".text = ''
              # Managed by Nix Darwin
              auth       optional       ${pkgs.pam-reattach}/lib/pam/pam_reattach.so ignore_ssh
              auth       sufficient     pam_tid.so
            '';
            etc."zshenv.local".text = ''
              if [[ -f "/opt/homebrew/bin/brew" ]] then
                eval "$(/opt/homebrew/bin/brew shellenv)"
              fi

              # A chat Rex starts reads no .zshrc, and the fixed PATH above drops the folder of Rex's own `rex`.
              path+=("$HOME/.local/bin")
              if [[ -n "$REX_BIN_DIR" ]] then
                path=("$REX_BIN_DIR" $path)
              fi
              
              function nixr() {
                # Anonymous GitHub API calls cap at 60/hour, which the input checks exhaust.
                NIX_CONFIG="access-tokens = github.com=$(gh auth token)" \
                  nix flake update --flake "$(readlink -f ~/.config/nix)" || return
                brew update || return
                sudo darwin-rebuild switch --flake "$(readlink -f ~/.config/nix)#mac"
              }
            '';
          };

        # Atuin's thread capture runs in its daemon. The store path changes only with atuin's
        # version, so nix-darwin restarts it on an upgrade (the CLI refuses an older daemon).
        launchd.user.agents.atuin-daemon = {
          command = "${pkgs.atuin}/bin/atuin daemon start";
          environment = {
            HOME = "/Users/${user}";
            PATH = "/run/current-system/sw/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          serviceConfig = {
            RunAtLoad = true;
            KeepAlive = true;
            StandardOutPath = "/Users/${user}/Library/Logs/atuin-daemon.log";
            StandardErrorPath = "/Users/${user}/Library/Logs/atuin-daemon.error.log";
          };
        };

        # Puts Ovis on the phone over the tailnet; the daemon also gives `tailscale` on PATH.
        services.tailscale.enable = true;

        fonts.packages = with pkgs;
          [
            # Icons for herdr-app when a font has no Nerd glyphs of its own (Maple Mono NF has them).
            nerd-fonts.symbols-only
            maple-mono.NF
            sketchybar-app-font
          ];

        homebrew = {
          enable = true;
          brews = [
            "sketchybar"
            "borders"
            "lua"
            "switchaudio-osx"
            "media-control"
            "tnk-studio/tools/lazykube"
            "vite-plus"
            "bjarneo/cliamp/cliamp"
            # Prebuilt release binaries; Nix compiled these on every nixpkgs bump.
            "hashicorp/tap/terraform"
          ];
          # Homebrew 6 loads non-official taps only when trusted; nix-darwin marks each one
          # trusted in the Brewfile, including the taps brews above come from.
          taps = map (name: { inherit name; trusted = true; }) [
            "FelixKratz/formulae"
            "nikitabobko/tap"
            "tnk-studio/tools"
            "bjarneo/cliamp"
            "hashicorp/tap"
          ];
          casks = [
            "android-studio"
            "ghostty"
            "claude-code@latest"
            "claude"
            "zen"
            "aerospace"
            "sf-symbols"
            "karabiner-elements"
            # The cask self-updates, so a plain upgrade skips it and v1 never moved to
            # v2 (the Tahoe build). Greedy makes the rebuild upgrade it anyway.
            { name = "raycast"; greedy = true; }
            "sublime-text"
            "postman"
            "visual-studio-code"
            "docker-desktop"
            "transmission"
            "vorssaint"
            # Herdr's desktop app: nixpkgs' herdr-desktop trails upstream's releases by weeks.
            "herdr-app"
            # Dictation into any app: Claude Code's own voice needs a claude.ai sign-in, which
            # the proxy's ANTHROPIC_AUTH_TOKEN overrides.
            "handy"
            # Casks, not masApps: mas finds installed apps through Spotlight, which is off here,
            # so bundle reinstalled them on every rebuild.
            "whatsapp"
            "windows-app"
          ];
          onActivation.cleanup = "zap";
          # Off until nix-homebrew#194 merges: auto-update re-execs a wrapper that drops
          # /opt/homebrew/bin, so bundle can't find mas (#189). nixr's `brew update` refreshes taps.
          onActivation.autoUpdate = false;
          onActivation.upgrade = true;
        };

        system.activationScripts.applications.text =
          let
            env = pkgs.buildEnv {
              name = "system-applications";
              paths = config.environment.systemPackages;
              pathsToLink = [ "/Applications" ];
            };
          in
          pkgs.lib.mkForce ''
            # Set up applications.
            echo "setting up /Applications..." >&2
            rm -rf /Applications/Nix\ Apps
            mkdir -p /Applications/Nix\ Apps
            find ${env}/Applications -maxdepth 1 -type l -exec readlink '{}' + |
            while read -r src; do
              app_name=$(basename "$src")
              echo "copying $src" >&2
              ${pkgs.mkalias}/bin/mkalias "$src" "/Applications/Nix Apps/$app_name"
            done
          '';

        system.defaults = {
          dock = {
            autohide = true;
            show-recents = false;
            mru-spaces = false;
          };
          finder = {
            AppleShowAllExtensions = true;
            ShowPathbar = true;
            ShowStatusBar = true;
          };
          loginwindow.GuestEnabled = false;
          NSGlobalDomain = {
            AppleICUForce24HourTime = true;
            AppleInterfaceStyle = "Dark";
            AppleShowAllExtensions = true;
            KeyRepeat = 2;
            InitialKeyRepeat = 15;
            NSWindowShouldDragOnGesture = true;
            "com.apple.swipescrolldirection" = false;
            "com.apple.keyboard.fnState" = true;
            _HIHideMenuBar = true;
          };
          # macOS 26 reads these keys, not the ByHost ones system.defaults.controlcenter
          # writes. All three stay one click away in Control Centre itself.
          CustomUserPreferences."com.apple.controlcenter" = {
            "NSStatusItem VisibleCC WiFi" = false;
            "NSStatusItem VisibleCC Sound" = false;
            "NSStatusItem VisibleCC NowPlaying" = false;
          };
        };

        # Keyboard
        system.keyboard.enableKeyMapping = true;
        system.keyboard.remapCapsLockToEscape = true;

        # Custom keyboard layouts: copy real files into /Library/Keyboard Layouts.
        # macOS doesn't reliably load symlinked layouts, so we copy (not link).
        # The bundle is vendored under ./keyboard-layouts and MUST stay git-tracked
        # or the flake won't see it. After a rebuild you still have to log out/in
        # and enable "Lithuanian - Numeric" in System Settings > Keyboard >
        # Text Input > Input Sources (the enabled-sources list isn't declarative).
        system.activationScripts.postActivation.text = ''
          echo "installing custom keyboard layouts..." >&2
          install -d "/Library/Keyboard Layouts"
          rm -rf "/Library/Keyboard Layouts/lithuanian-numeric.bundle"
          cp -R "${./keyboard-layouts/lithuanian-numeric.bundle}" "/Library/Keyboard Layouts/lithuanian-numeric.bundle"

          # Run after package activation, as the owner of the dotfiles (never root).
          # Resolve the checkout through its Stowed flake, independent of shell cwd.
          echo "refreshing declarative agent setup..." >&2
          /usr/bin/sudo -H -u ${user} /usr/bin/env -i \
            HOME="/Users/${user}" USER="${user}" LOGNAME="${user}" \
            PATH="${config.system.path}/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
            ${pkgs.bash}/bin/bash -c '
              set -euo pipefail
              flake_dir=$(readlink -f "$HOME/.config/nix")
              repo=$(cd "$flake_dir/../../.." && pwd -P)
              exec bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --apply --integrations
            ' || exit 1

          # Free ⌘Space for Raycast. -dict-add edits only Spotlight's entry (64);
          # CustomUserPreferences would overwrite every other system shortcut.
          echo "disabling Spotlight's ⌘Space..." >&2
          launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- \
            defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 \
            '<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>'
          launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- \
            /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u

          # The nix.gc launchd timer below never fires: every rebuild rewrites and
          # reloads its plist, which re-registers the calendar trigger from scratch
          # and drops any pending event. Collect here instead, where it always runs.
          # Count-based, not time-based, so rollback depth doesn't drift with how
          # often we rebuild. nix-collect-garbage has no +N flag, hence two steps.
          echo "collecting nix garbage..." >&2
          ${config.nix.package}/bin/nix-env -p /nix/var/nix/profiles/system --delete-generations +3
          ${config.nix.package}/bin/nix-store --gc
        '';

        # Add ability to used TouchID for sudo authentication
        security.pam.services.sudo_local.touchIdAuth = true;

        # Necessary for using flakes on this system.
        nix.settings.experimental-features = "nix-command flakes";

        # Automatic store optimization - runs weekly on Sunday at 3am
        nix.optimise = {
          automatic = true;
          interval = { Weekday = 0; Hour = 3; Minute = 0; };
        };

        # Set Git commit hash for darwin-version.
        system.configurationRevision = self.rev or self.dirtyRev or null;

        # Used for backwards compatibility, please read the changelog before changing.
        # $ darwin-rebuild changelog
        system.stateVersion = 5;

        # The platform the configuration will be used on.
        nixpkgs.hostPlatform = system;
      };

      homebrewModules = user: [
        nix-homebrew.darwinModules.nix-homebrew
        {
          nix-homebrew = {
            enable = true;
            user = user;
          };
        }
      ];

      # A lab (papulab): the always-on Mac that herdr drives over ssh. Its Claude accounts sit
      # behind CLIProxyAPI; keys live in ~/.cli-proxy-api, never in this public repo.
      lab = name: user: { pkgs, ... }: {
        # Its panes show in the main Mac's herdr-app window, so the prompt names this Mac (ohmyposh zen.toml).
        environment.variables.PROMPT_SHOWS_HOST = "1";
        networking.hostName = name;
        networking.computerName = name;
        networking.localHostName = name;

        services.openssh.enable = true;

        # pmset rather than power.sleep: nix-darwin sets that through systemsetup,
        # which needs Full Disk Access. disablesleep keeps it awake with the lid shut.
        system.activationScripts.postActivation.text = ''
          echo "keeping papulab awake..." >&2
          pmset -a sleep 0 disksleep 0 disablesleep 1
          # Nobody searches a headless lab, and indexing every node_modules swamps its CPU.
          mdutil -a -i off >/dev/null
        '';

        environment.systemPackages = [ pkgs.cliproxyapi ];

        launchd.user.agents.cliproxyapi = {
          command = "${pkgs.writeShellScript "cliproxyapi-start" ''
            set -euo pipefail
            dir="$HOME/.cli-proxy-api"

            make_key() {
              if [ ! -e "$dir/$1" ]; then
                (umask 077; /usr/bin/openssl rand -hex 32 > "$dir/$1")
              fi
            }

            # The proxy hashes the management key in place on start, hence the plain copy.
            write_config() {
              if [ ! -e "$dir/config.yaml" ]; then
                (umask 077; cat > "$dir/config.yaml" <<EOF
            config-version: 8
            server:
              host: "127.0.0.1"
              port: 8317
            management:
              secret-key: "$(cat "$dir/management-key")"
            access:
              api-keys:
                - "$(cat "$dir/client-key")"
            # Keep a session on its account: moving it loses the prompt cache.
            routing:
              session-affinity: true
            EOF
                )
              fi
            }

            mkdir -p "$dir"
            chmod 700 "$dir"
            make_key client-key
            make_key management-key
            write_config
            exec ${pkgs.cliproxyapi}/bin/cliproxyapi -config "$dir/config.yaml"
          ''}";
          environment.HOME = "/Users/${user}";
          serviceConfig = {
            RunAtLoad = true;
            KeepAlive = true;
            StandardOutPath = "/Users/${user}/Library/Logs/cliproxyapi.log";
            StandardErrorPath = "/Users/${user}/Library/Logs/cliproxyapi.error.log";
          };
        };
      };

      # Every shell, herdr's included, sends Claude Code through a CLIProxyAPI once this Mac has the
      # proxy's client key in ~/.cli-proxy-api/<key>. shellInit, not extraInit: herdr's terminals
      # inherit nix-darwin's run-once flag with stale values.
      claudeThroughProxy = url: key: {
        programs.zsh.shellInit = ''
          if [ -r "$HOME/.cli-proxy-api/${key}" ]; then
            export ANTHROPIC_BASE_URL=${url}
            export ANTHROPIC_AUTH_TOKEN="$(cat "$HOME/.cli-proxy-api/${key}")"
          fi
        '';
      };

      # What a role adds to every Mac's configuration: the main Mac sends Claude Code to the dev box's
      # pool over the tailnet (its calls leave through the office), a lab runs its own proxy and uses it.
      roleModules = name: user: {
        main = [ (claudeThroughProxy "http://devbox:8317" "devbox-key") ];
        lab = [ (lab name user) (claudeThroughProxy "http://127.0.0.1:8317" "client-key") ];
      };

      mkMac = name: machine: nix-darwin.lib.darwinSystem {
        modules = [ (configuration machine.user) ]
          ++ (roleModules name machine.user).${machine.role}
          ++ homebrewModules machine.user;
      };
    in
    {
      darwinConfigurations = nixpkgs.lib.mapAttrs mkMac machines;

      # # Expose the package set, including overlays, for convenience.
      # darwinPackages = self.darwinConfigurations."mac".pkgs;

      # homeConfigurations.${user} = home-manager.lib.homeManagerConfiguration {
      #   inherit pkgs;
      #   modules = [{
      #     programs.home-manager.enable = true;
      #     home = {
      #       sessionPath = [
      #         "/run/current-system/sw/bin"
      #         "$HOME/.nix-profile/bin"
      #       ];
      #       username = user;
      #       homeDirectory = "/Users/${user}";
      #       stateVersion = "25.05";
      #       activation.startBrewServices = home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      #         export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/run/current-system/sw/bin:$HOME/.nix-profile/bin:$PATH"
      #         echo "Starting brew services..."
      #         brew services restart sketchybar
      #       '';
      #     };
      #   }];
      # };
      # apps.${system}.switchAll = {
      #   type = "app";
      #   program = builtins.toString (pkgs.writeShellScript "switch-all"
      #     ''
      #       set -e
      #       echo "Switching system configuration (nix-darwin)..."
      #       darwin-rebuild switch --flake "${toString self}#mac"
      #       echo "Switching user configuration (Home Manager)..."
      #       home-manager switch --flake "${toString self}#${user}"
      #     '');
      # };
    };
}
