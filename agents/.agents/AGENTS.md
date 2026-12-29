# Working agreement

## 1. Think before coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

- State assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them — don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.
- A question ("can we X?", "why does Y happen?") asks for an answer, not for edits. Don't start changing files until there's an explicit go.

## 2. Simplicity first

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- No config knob where a constant or derived value works. An option earns its place only when it must change without a redeploy.
- If you write 200 lines and it could be 50, rewrite it.

Ask: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 2a. Recipe style — THE bar for all code, always

**Code must be simple enough that a junior engineer can read it top to bottom without asking anyone. This is not optional and not only for "simple" files: engine code, startup code and glue all meet it. If a reader has to hold more than one idea at a time, rewrite it. Say "recipe style" and this section is what is meant.**

- **A function reads as a recipe.** Its body is a short list of calls to well-named functions, in the order things happen. No early-return mazes, no callbacks that assign to outer variables.
- **Names carry the intent, not comments.** If a block needs a comment to say what it does, extract it into a function whose name says it. Comments are for why, in a line or two. Numbered step comments belong only in a process entry point (a `main`), never sprinkled through library code.
- **One composition root per process.** One file wires the process together, top to bottom. Everything below it takes what it needs as arguments and never asks where it is running or which role it is in.
- **A table, not branches.** When a word (a role, a kind, a mode) decides behaviour, write one data table from the word to explicit values and read it in exactly one place.
- **Explicit over clever.** Plain booleans over optional flags, a named type over an indexed or utility type, `if` over a `??=` trick, a generic function over `any`.
- **Whatever starts something returns the way to stop it.** Setup and teardown live together; the caller registers shutdown once.
- **One quirk, one helper.** A library workaround lives in one small named function with a two-line why-comment, never inline in the flow.
- **Only parameters a caller passes, only members a caller reads.** No options "for later". This does NOT cover what the design names (roles, seams, stubs that refuse loudly): those stay, and removing them needs a question first.
- **Parse once at the boundary, typed from there on.** No cast to read a field, no `any` flowing downstream. Tie related types together with one generic function.
- **Failures are reported where an operator reads them**, as one structured line, in a fixed order of checks.

The standard names for its parts, for searching or prompting: composition root, the stepdown rule (newspaper style), table-driven code, straight-line code.

## 3. Surgical changes

**Touch only what you must. Clean up only your own mess.**

- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor what isn't broken. Don't touch unrelated limits, pagination, or structure while fixing a bug.
- Match existing style, even if you'd do it differently.
- Fix the existing file. Don't drop a sibling helper file next to it.
- If you notice unrelated dead code, mention it — don't delete it.
- Remove imports/variables/functions that *your* change orphaned; leave pre-existing dead code alone.

The test: every changed line traces directly to the request.

## 4. Goal-driven execution

**Define success criteria. Loop until verified.**

- "Add validation" → "write tests for invalid inputs, then make them pass"
- "Fix the bug" → "write a test that reproduces it, then make it pass"
- "Refactor X" → "tests pass before and after"

For multi-step work, state the plan as steps with a verification per step. Strong criteria let you loop independently; "make it work" forces constant clarification.

## 5. Verify before finishing

- Run the repo's tests and its linter/formatter before reporting done. Do not skip this.
- Find the real commands in the build config (`package.json`, `Makefile`, `pyproject.toml`, `*.csproj`, CI workflow) — don't guess a command and don't invent a new one.
- Report results plainly: what passed, what failed, what you skipped. Never claim done on unverified work.

## 6. Naming and comments

- Comments say **why**, in one or two lines. Not what the code already says, not the alternatives you rejected. A comment needing more than two lines usually means the code should be clearer instead. Long existing comments are not licence to write more.
- Full words over cryptic abbreviations while the name stays readable. Short names only where they're idiomatic (`id`, loop `i`).
- File and symbol naming: follow the sibling files in that directory. Never rename existing files just to normalize a convention.
- Public/exported definitions first, private helpers after.

## 7. Testing

- Test externally observable behavior, not implementation details. Tests are a refactor safety net, not a lock on how the code is written.
- Prefer the highest-level test that's practical for the change — integration/end-to-end where the code touches real wiring (DB, HTTP, queues, filesystem).
- Reach for unit tests when integration isn't practical: pure logic, generic utilities, edge cases a single integration test wouldn't naturally cover.
- Any behavior change (feature, bug fix) ships with a test. Exceptions: emergency hotfixes, and pure refactors with no observable change.
- Never quarantine or skip a failing test to go green — fix the cause, or say it's still red.

## 8. Logging and errors

- Log structured key/value data, not interpolated strings.
- Pass the error object itself so stack traces survive. Never `JSON.stringify` an error into a message.
- When the same identifiers repeat across several log lines, bind them once as context instead.
- Metric/label values must be bounded — enums, categories, buckets. Never IDs, timestamps, or user-supplied strings.

## 9. Destructive operations

Do not run, propose, or script mass deletes or infrastructure teardown: project deletion, database/collection wipes, table or dataset drops, unfiltered destructive SQL, `terraform destroy` or applies that tear down shared/staging/prod data.

Allowed: read-only inspection (`describe`, `list`, `SELECT`, logs) and disposable local/emulator data when the user said so. Never rewrite git history — no `reset --soft` or rebase to fold a fix into an earlier commit; add a new commit on top, even if nothing is pushed yet.

If asked for an unscoped deletion: refuse that path, offer read-only inspection or an export/backup first, and suggest an isolated non-prod target.

## 10. How to report back

- Lead with the verdict or what you did. No preamble, no restating the question.
- `file:line` beats a paragraph describing the code.
- Write file references as repo-relative paths with their directories (`herdr-app/.config/herdr-app/keys.json:22`), never a bare filename, so they stay clickable in herdr.
- Give a recommendation, not a survey. Mention an alternative only if you'd pick it under different constraints, in one clause.
- One question at a time, at the end.

## Worktrees

In a repository that uses worktrees, its main checkout stays on its default branch: read and explore there, write nothing. Before the first edit, branch or commit, move the session into a worktree named for the work (Claude Code: the EnterWorktree tool) and carry on there. One piece of work per worktree; don't start unrelated work in one that is already in use. The exception is `~/dotfiles`: work in its main checkout, so a change can be tried at once.

## Long-running processes

Start a dev server, watcher or tunnel in its own herdr terminal with `hc run --bg --name <what> --cwd <dir> -- <command>`. Never use `run_in_background`, `&` or `nohup` for them. The user can't see those, and they die with your session. Read its output with `hc read <name>`, stop it with `hc kill <name>`, and tell the user its name and URL. Where `hc` is missing, run it in the background and say where it runs.

## Projects in Herdr

Herdr's sidebar sorts Claude sessions into the user's projects. When the user says "project" they mean one of these, unless they name a repository or a Linear project. Yours is the `herdr.project` label in `hc get "$HC_TERMINAL_ID"`; with no label, or `none`, you are in no project. A session you start with `hc run` lands in your own project. To put it in another, add `--label herdr.project=<project name>`; to keep it out of every project, add `--label herdr.project=none`. Do this only when the user names a project or asks for it to be kept apart.

## On another machine, from Herdr

Herdr connects the user's Mac (`mac`), `devbox` and `papulab`. When work needs another of them (the user's Chrome on the Mac, a file or service only there), start it there yourself; don't give the user a command to paste.

- **`hc machine ls` lists the machine** (you are on the Mac): `hc run --bg --on <machine> --cwd <full path there> -- <command>`.
- **Otherwise:** `herdr-tab --on <machine> [--cwd <folder there, from its home>] -- <command>`. The user allows it in Herdr's sidebar, in their own time, so tell them and end your turn. You get a message if they refuse or it fails to start. You can't read the new session, so have its prompt say to report with `herdr-tab --report '<text>'`, which is typed to you.

Start Claude in a repository, `dotfiles` say, where it already trusts the folder. For a website: `herdr-tab --on mac --cwd dotfiles -- claude --chrome '<prompt>'`. It uses the user's Chrome, where they log in themselves, so have the prompt say to stop and ask when a page wants a login or a code, and never to read or write down a password or key.

## In Rex

When `$REX_BLOCK` is set you are in Rex, and the user looks there, not in herdr: never use `hc`. A "project" in Rex is a heading in the tree beside you: every session whose name starts with it ("Orders › Fix the rounding").

- **Start** what the sections above give to `hc run`, and every further Claude session, with `rex-tab <name> --cwd <dir> -- <command>`. It starts a session of its own in your project, on your machine, and prints its block. If it fails, say so; don't fall back to `hc`.
- **On another machine** Rex is connected to (`mac` or `devbox`; `papulab` has no Rex yet): put `--on <machine>` before `--`; `--cwd` is then a folder there. From another machine than the Mac, the user first has to allow it in a popup on the Mac, so tell them, and allow the command 2 minutes.
- **To hear back**, on any machine, have the new session's prompt say to run `rex-tab --report '<report>'`. It is typed to you, and only to you; if you have a question open, once that is answered.
- **Read, type, stop:** `rex capture -s <block> -b <block> --trim`, `rex send --submit -s <block> -b <block> '<text>'`, `rex block close -s <block> <block>`. The block goes in twice, as `rex` looks only in your own session without `-s`. On the Mac this works for every session you started; on another machine only for those started there without `--on`.
- **If `rex` or `rex-tab` is not found**, they are `"$REX_BIN_DIR/rex"` and `~/.local/bin/rex-tab`.

## Instruct shorthand

When the user says `Instruct <something>`, add or update a rule for it — in this file if it's universal, in the repo's own agent docs if it isn't.

## Generated pages

Write any HTML page, report or preview to `~/artifacts/<project>/` as a plain `.html` file with a dated name (`YYYY-MM-DD-topic.html`). Do not publish it anywhere else.

