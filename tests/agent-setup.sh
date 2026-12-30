#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
home=$scratch/home
mkdir -p "$home/.claude" "$home/.codex"
mkdir -p "$home/.claude/skills/wizard"
printf 'local skill notes' > "$home/.claude/skills/wizard/local-notes.txt"
printf '{"permissions":{"allow":["Bash(pnpm:*)"]},"unknown":42,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"keep-claude-hook"},{"type":"command","command":"bash ~/.claude/hooks/herdr-agent-state.sh session"}]}]}}\n' > "$home/.claude/settings.json"
printf 'original agreement' > "$home/.claude/CLAUDE.md"
printf 'sandbox_mode="read-only"\n[projects."/example"]\ntrust_level="trusted"\n' > "$home/.codex/config.toml"
printf '[hooks]\nmanaged_dir="/example/hooks"\n[hooks.state.example]\ntrusted_hash="keep-trust"\n' >> "$home/.codex/config.toml"
printf '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"keep-codex-hook"},{"type":"command","command":"bash ~/.config/agent-setup/workmux-hook.sh codex done"}]}]}}\n' > "$home/.codex/hooks.json"
cp "$home/.claude/settings.json" "$scratch/original"
cp "$home/.codex/config.toml" "$scratch/codex"
bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --home "$home" --apply > "$scratch/first"
# Retired hooks (workmux's, herdr TUI's) go; hooks from elsewhere stay.
for agent in claude codex; do
  file=$home/.$agent/hooks.json
  [[ $agent != claude ]] || file=$home/.claude/settings.json
  jq -e --arg agent "$agent" '[.hooks.Stop[].hooks[].command | select(contains("resume-hook.sh") | not)] == ["keep-" + $agent + "-hook"]' "$file" >/dev/null
done
jq -e '.permissions.allow == ["Bash(pnpm:*)"] and .unknown == 42' "$home/.claude/settings.json" >/dev/null
jq -e '[.hooks.PreToolUse[].hooks[].command] | any(contains("main-checkout-hook.sh"))' "$home/.claude/settings.json" >/dev/null
jq -e '[.hooks.SessionStart, .hooks.UserPromptSubmit, .hooks.Stop, .hooks.SessionEnd] | all(any(.hooks[].command | contains("resume-hook.sh")))' "$home/.claude/settings.json" >/dev/null
dasel -i toml -o json < "$home/.codex/config.toml" | jq -e '.sandbox_mode == "workspace-write" and .projects["/example"].trust_level == "trusted"' >/dev/null
dasel -i toml -o json < "$home/.codex/config.toml" | jq -e '.hooks.state.example.trusted_hash == "keep-trust" and .hooks.managed_dir == "/example/hooks"' >/dev/null
dasel -i toml -o json < "$home/.codex/config.toml" | jq -e '.tui.keymap.global.open_transcript == "ctrl-o" and .tui.keymap.global.copy == "alt-c" and .tui.keymap.composer.submit == ["enter"]' >/dev/null
dasel -i toml -o json < "$home/.codex/config.toml" | jq -e '.tui.status_line == []' >/dev/null
[[ $home/.claude/CLAUDE.md -ef $repo/agents/.agents/AGENTS.md ]]
[[ -L $home/.claude/skills/wizard ]]
bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --home "$home" --apply > "$scratch/second"
# Codex trusts hooks by position, so atuin keeps its place across applies.
for agent in claude codex; do
  file=$home/.$agent/hooks.json
  [[ $agent != claude ]] || file=$home/.claude/settings.json
  jq -e '[.hooks.PostToolUse[].hooks[].command] | length == 1 and (.[0] | contains("atuin hook"))' "$file" >/dev/null
done
dasel -i toml -o json < "$home/.codex/config.toml" | jq -e '.mcp_servers.atuin.args == ["mcp"]' >/dev/null
[[ $(find "$home/.local/state/agent-setup/backups" -name manifest.json | wc -l | tr -d ' ') == 1 ]]
manifest=$(find "$home/.local/state/agent-setup/backups" -name manifest.json)
bash "$repo/agents/.config/agent-setup/apply.sh" --rollback "$manifest" >/dev/null
cmp "$scratch/original" "$home/.claude/settings.json"
cmp "$scratch/codex" "$home/.codex/config.toml"
[[ $(cat "$home/.claude/CLAUDE.md") == 'original agreement' ]]
[[ $(cat "$home/.claude/skills/wizard/local-notes.txt") == 'local skill notes' ]]
printf '{"tui":{"local":true,"old":1}}' > "$scratch/live"
printf '{"tui":{"notifications":false}}' > "$scratch/wanted"
printf '{"test":{"tui":{"old":1}}}' > "$scratch/previous"
jq -n --slurpfile live "$scratch/live" --slurpfile wanted "$scratch/wanted" --slurpfile previous "$scratch/previous" --arg name test --argjson protected '["permissions"]' -f "$repo/agents/.config/agent-setup/merge.jq" |
  jq -e '.tui == {local:true, notifications:false}' >/dev/null
printf '{"permissions":{}}' > "$scratch/wanted"
if jq -n --slurpfile live "$scratch/live" --slurpfile wanted "$scratch/wanted" --slurpfile previous "$scratch/previous" --arg name test --argjson protected '["permissions"]' -f "$repo/agents/.config/agent-setup/merge.jq" >/dev/null 2>&1; then echo 'protected setting accepted' >&2; exit 1; fi
printf 'Shell setup tests passed: merge, protection, hooks, Stow, idempotence, rollback.\n'
# Declared Claude plugins, in a home that counts as the real one.
plugin_home=$scratch/plugin-home
mkdir -p "$plugin_home" "$scratch/bin"
printf '{"mcpServers":{"atuin":{}}}\n' > "$plugin_home/.claude.json"
export TEST_CALLS=$scratch/calls
# A fake claude records what an install or a marketplace add would leave behind.
mkdir -p "$plugin_home/.claude/plugins"
printf '{}\n' > "$plugin_home/.claude/plugins/known_marketplaces.json"
printf '{"plugins":{}}\n' > "$plugin_home/.claude/plugins/installed_plugins.json"
cat > "$scratch/bin/claude" <<'MOCK'
#!/usr/bin/env bash
printf 'claude %s\n' "$*" >> "$TEST_CALLS"
plugins=$HOME/.claude/plugins
if [[ "$1 $2" == 'plugin install' ]]; then
  jq --arg plugin "$3" '.plugins[$plugin] = [{}]' "$plugins/installed_plugins.json" > "$plugins/next" && mv "$plugins/next" "$plugins/installed_plugins.json"
elif [[ "$1 $2 $3" == 'plugin marketplace add' ]]; then
  jq --arg name "${4##*/}" '.[$name] = {}' "$plugins/known_marketplaces.json" > "$plugins/next" && mv "$plugins/next" "$plugins/known_marketplaces.json"
fi
MOCK
# What drawing in Claude's replies needs is neither downloaded nor run here: every check of it passes.
export MERMAID_SHA256=$(sed -n 's/^MERMAID_SHA256=//p' "$repo/rex/.config/rex/answers/draw/setup.sh")
printf '#!/bin/sh\n' > "$scratch/bin/curl"
printf '#!/bin/sh\n[ "$1" != -c ] || echo "$MERMAID_SHA256"\n' > "$scratch/bin/python3"
chmod +x "$scratch/bin/claude" "$scratch/bin/curl" "$scratch/bin/python3"
: > "$TEST_CALLS"
HOME=$plugin_home PATH=$scratch/bin:$PATH bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --home "$plugin_home" --apply --integrations >/dev/null
grep -qx 'claude plugin marketplace add karanb192/claude-code-mods' "$TEST_CALLS"
grep -qx 'claude plugin install cache-tax@claude-code-mods --scope user' "$TEST_CALLS"
[[ -e $plugin_home/.local/share/claude-answers/ready ]] || { echo 'drawing in replies was not set up' >&2; exit 1; }
# A plugin removed by hand comes back without adding its known marketplace again.
printf '{"plugins":{}}\n' > "$plugin_home/.claude/plugins/installed_plugins.json"
: > "$TEST_CALLS"
HOME=$plugin_home PATH=$scratch/bin:$PATH bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --home "$plugin_home" --apply --integrations >/dev/null
grep -qx 'claude plugin install cache-tax@claude-code-mods --scope user' "$TEST_CALLS"
if grep -q 'claude plugin marketplace add' "$TEST_CALLS"; then echo 'known marketplace added again' >&2; exit 1; fi
: > "$TEST_CALLS"
HOME=$plugin_home PATH=$scratch/bin:$PATH bash "$repo/agents/.config/agent-setup/apply.sh" --repo "$repo" --home "$plugin_home" --apply --integrations >/dev/null
if grep -q '^claude plugin' "$TEST_CALLS"; then echo 'installed Claude plugin reinstalled' >&2; exit 1; fi
echo 'Plugin tests passed: missing Claude plugins install, installed ones are skipped.'
