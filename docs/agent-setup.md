# Shared Claude and Codex setup

The `agents` Stow package owns the shared working agreement, portable skills and native preference fragments. Claude-specific UI files remain in the `claude` package. herdr-app owns launch/navigation. Codex's unattended-run policy is managed separately from Claude's permissions.

## Apply

Refresh everything with one command, from any directory:

```sh
nixr
```

Nix post-activation runs the agent setup as your user, with the newly installed
tools on PATH. It resolves the checkout through `~/.config/nix`, merges settings,
Stows files and installs Claude's MCP server and plugins. A setup failure fails activation rather than reporting a
successful refresh. `install.sh` also runs the same idempotent setup for bootstrap.

For a pinned refresh without updating dependencies, run
`sudo darwin-rebuild switch --flake ~/dotfiles/nix/.config/nix#mac`; it performs
the same automatic setup. To review settings changes without applying them, run
`bash agents/.config/agent-setup/apply.sh --repo "$HOME/dotfiles" --integrations`.

Codex uses the unmodified Nixpkgs package. Updates follow the
versions packaged in Nixpkgs and recorded in `flake.lock`.

The `codex-remote` launchd agent names `/run/current-system/sw/bin/codex` rather
than a store path. nix-darwin reloads a user agent whose plist differs from the
installed one, and a store path changes on every rebuild, so baking one in
restarted the app-server daemon on every single activation. The generated plist
now carries no store path at all, so package changes leave it untouched. It also
means the daemon keeps running the Codex it started with until something
restarts it. Note that `nixr`
updates flake inputs first, so it can move Codex to a new version while sessions
started on the old one are still attached.

`install.sh` runs this same setup before the other Stow packages. The flake declares Stow, jq, dasel 3+ and fzf. `install.sh` builds the flake before it. Scripts use Bash and macOS utilities.

All owned configuration sources use TOML, including Claude's keybindings and theme. Dasel converts TOML to native JSON where Claude requires it, and converts Codex's merged settings back to TOML. Generated backup manifests and runtime state use JSON; they are not configuration declarations. Existing `jq` resolved to Apple's signed `/usr/bin/jq`; the explicit flake entry makes it a declared Nix dependency on fresh machines.

Each apply that changes files prints a rollback manifest. Restore it with:

```sh
bash agents/.config/agent-setup/apply.sh --repo "$PWD" --rollback /path/printed/by/apply/manifest.json
```

Rollback restores owned files. It does not restart agents or revert running processes. Backups contain the original local settings and are kept under `~/.local/state/agent-setup/backups`, outside Git.

## Change preferences

| Preference | Source |
| --- | --- |
| Shared working agreement | `agents/.agents/AGENTS.md` |
| Portable skills | `agents/.agents/skills/` |
| Default agent and agent keys | `herdr-app/.config/herdr-app/mods/keys/main.js` |
| Claude preferences | `agents/.config/agent-setup/claude.toml` |
| Codex preferences | `agents/.config/agent-setup/codex.toml` |
| Atuin shell-history hooks for both agents | `agents/.config/agent-setup/atuin-hooks.json` |
| A Claude session comes back after its herdr terminal is lost | `agents/.config/agent-setup/resume-hook.sh` |
| Claude keybindings and theme | `agents/.config/agent-setup/claude-{keybindings,theme}.toml` |
| Claude statusline and output style | `claude/.claude/` |

Settings fragments are merged; unrelated live settings survive. Removing a previously owned preference removes it only when its live value still equals the old managed value. Protected permission/trust fields are rejected and checked for preservation, except Codex's explicitly managed approval policy, reviewer and sandbox mode. Hooks from other tools keep their entries. Retired hooks (workmux's, the herdr TUI integration's) are removed.

Codex uses `on-request` approvals with `auto_review`, a `workspace-write` sandbox and `sandbox_workspace_write.network_access = false`. Eligible escalations go to an automatic reviewer; a rejection can still interrupt unattended work. This does not grant full access or blanket approval for Python or shell scripts. Existing trust records and additional writable roots remain local and unchanged. These settings take effect after applying the fragment and starting a new Codex session; managed policies or launch overrides can take precedence.

The default agent is Claude, started as plain `claude`. Codex receives no translated bypass option. Claude forks retain the existing transcript-based permission-mode lookup.

## Controls

herdr-app's prefix keys live in `herdr-app/.config/herdr-app/mods/keys/main.js`.

| Key | Action |
| --- | --- |
| prefix + Shift+C | New tab with configured default agent |
| Ctrl+Shift+C | New split with configured default agent |
| prefix + f / F | Fork the focused Claude session into a pane / tab |
| prefix + < | Rename the focused Claude session (empty: Claude names it) |
| Ctrl+G in either agent | External editor (`EDITOR=nvim`) |
| Ctrl+O in either agent | Native transcript view |
| Alt+C in Codex | Copy |

Claude's teammate preview moves to Alt+O. Ctrl+Shift+Minus stays herdr-app split; Claude undo retains Ctrl+Underscore. Shift+Up/Down stay workspace navigation; Claude's other message-selector top/bottom shortcuts remain. Specialized team/task/mode controls retain native semantics.

Claude's own statusline (`claude/.claude/statusline-command.sh`) shows
directory, branch, model and effort, and context used.
Codex keeps its native Catppuccin syntax theme, keypress hints, and native
context indicator.

Forks read the focused Claude's session from `~/.claude/sessions/<pid>.json`; Codex sessions have no fork key.

## Intentional differences

- Models, reasoning effort, permission systems, queuing/planning, collaboration, native rendering, memory and remote-access features remain separate.
- Claude plugins and their marketplaces are declared in its preference fragment; apply with `--integrations` installs missing ones, and they auto-update. Native provider plugins are not converted to another provider's packaging format.
- Installed provider/third-party plugin caches and credentials are not copied into dotfiles.

## Voice

Claude's native voice is preserved. For Codex CLI, enable macOS Dictation under System Settings > Keyboard > Dictation, select a free shortcut, and dictate into the composer. Review the text before submitting. This needs a real microphone/terminal test; no unverified macOS defaults or microphone permissions are written by setup.

Codex's `realtime_conversation` feature was marked under development by the installed CLI and is not enabled in the baseline. Desktop voice is a separate native feature, dependent on account/rollout availability.

## Verification

```sh
bash tests/agent-setup.sh
```

Verified during implementation:

- Temporary-home Stow installation, second-apply idempotence and rollback.
- Native settings merge and preservation of permissions/unrelated settings.
- Codex app-server accepted the native preference fragment.

Still requires an interactive pass after activation: dictation; native agent launch/fork/restore; common keyboard gestures.
