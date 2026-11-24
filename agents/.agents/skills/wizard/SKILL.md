---
name: wizard
description: Generate an interactive bash wizard that walks a human through steps only they can perform. Use when provisioning infrastructure, setting up credentials or CI secrets, walking an unfamiliar third-party dashboard, or running a one-off migration or cutover. Don't invoke this for steps the agent can perform itself.
---

# Wizard

A **wizard** is a bash script that walks a human, step by step, through a manual procedure that's tedious to do by hand and tedious to re-explain to an AI every time. It opens each URL, says exactly what to click and copy, captures the values, writes them where they belong (`.env`, GitHub secrets), confirms at every stage, and shows how many stages are left. It might configure third-party services, run a one-off migration, or move the project from one state to another.

The delightful UX is already solved by [template.sh](template.sh): a checklist before the first question, stage-by-stage progress, picks with the arrow keys, one plan to confirm, waits that show progress on one line, a failed stage retried in place, a run that picks up at the stage it stopped at, cross-platform URL opening (including WSL), hidden secret entry, idempotent `.env` upserts, `gh secret`/`gh variable` writes, and a closing summary. **Your job is only to scope the procedure and author its stages.** The library above the `STAGES` marker is identical in every wizard; that consistency is the point: never hand-edit it.

A wizard is ephemeral by default: built for one run, saved to a scratch or `scripts/` path, deleted when the job's done. Commit it only when the user wants a repeatable setup path that should live in the repo.

## Process

### 1. Scope the procedure

Work out every manual step the human must take and every value that gets captured along the way. Read the repo first, don't ask cold:

- For setup: `.env`, `.env.example`, `.env.*`, `README`, `docker-compose*`, framework config, and `.github/workflows/*` (every `secrets.*` / `vars.*` reference is a value the wizard must produce).
- For a migration or transition: the current state, the target state, and the irreversible actions between them.

Then show the user the ordered list of stages and the values each produces, and confirm: they may add, drop, or reorder.

**Done when:** every stage is named in order, and for each captured value you know (a) where the human gets it, (b) where it's written (`.env`, a GitHub secret, both, or nowhere; some stages are pure actions), and (c) whether it's secret (hidden entry) or public.

### 2. Map each stage's journey

For each stage, write the precise path a human follows: which URL to open, what to do there, where a value is shown, which variable it fills: e.g. "Dashboard → Developers → API keys → Reveal test key → copy". Where you don't actually know the current UI or the exact command, say so and ask the user or check the docs: never invent steps that may not exist.

**Done when:** every stage traces to concrete instructions a stranger could follow.

### 3. Author the wizard

Copy `template.sh` to the target path. Replace the example stage with one function per step, and in `run_wizard` one `stage "Name" function` line for each, in dependency order. Set `TOTAL_STAGES` to the number of stages you wrote. Use the library helpers:

- **Before the first question:** `banner`, then a `check "Label" "How to fix it" command...` for everything the run needs (tools, sign-ins, permissions), then `begin`. A human who cannot finish is told so before being asked anything.
- **Stages:** `stage "Name" function` is skipped by a later run once it finished, so a wizard that stopped picks up there. `stage_each_run` is for a stage no run may skip: a sign-in, or the pick of what the run is about. A stage hands on only what it wrote with `write_env`: a run that skips it gets those values and nothing else it set.
- **Asking:** `choose KEY "Prompt" option...` for anything that can be listed: fetch the list and let the human pick, and keep `ask`/`ask_secret` for what only they know. `open_url`, `say`/`step`/`note`/`warn` to guide.
- **Consent:** one `plan "line"...` before the first irreversible action, listing everything the run will do, in place of a `confirm` at each step. Keep `confirm` for a decision that cannot be put in the plan, and `pause` for "do this in the browser, then press Enter".
- **Waiting and failing:** `wait_for "Label" command...` for anything polled, never a loop that scrolls. `try "Label" command...` around one command that can fail for a reason the human can fix: it offers retry, skip or quit. `fail "Why"` where the stage cannot go on (the human is offered to run the stage again), `quit "Why"` where the human chose to stop, `on_exit function` for what a stage started and must stop.
- **Writing:** `write_env`, `set_secret`/`set_var`.

Hold the bar the template sets: open the URL before asking for its value, use `ask_secret` for anything secret, `write_env` every persisted value, `set_secret` only the values CI actually needs, and a `plan` or a `confirm` before any irreversible action. Each stage clears the screen so only the current step is visible: keep a stage to one focused task so nothing the human needs scrolls away. A retry of a failed stage runs every `stage_each_run` stage before it again with its saved answers, so such a stage must be safe to run twice. Don't touch the library above the marker.

### 4. Verify and hand off

- `bash -n <script>`; run `shellcheck` if available.
- `chmod +x <script>`.
- Don't run it end-to-end yourself: it opens browsers and blocks on human input. Trace it statically instead: every value from step 1 is captured and lands where step 1 said, and every `set_secret` name exactly matches a `secrets.*` reference in CI.
- Tell the user how to run it. If it's a repeatable setup path, commit it and link it from the README so the next person runs the script instead of asking an AI.
