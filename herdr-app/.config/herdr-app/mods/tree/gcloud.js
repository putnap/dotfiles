// Google ends a gcloud sign-in after about 18 hours. This Mac's sign-in is checked, one that ran out
// is a red shelf and a toast, either one click from signing in again, and the login goes on to every
// machine herdr reaches over ssh, so one click a day covers gcloud and ADC everywhere.
import { div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { exec, notify } from "herdr";
import { remoteMachines } from "./atuin-sync.js";

const SIGN_IN_COMMAND = "tree.gcloud-sign-in";

// gcloud's own login and ADC, the one SDKs and scripts read: both must renew a token.
const SIGNED_IN = "gcloud auth print-access-token >/dev/null 2>&1 && gcloud auth application-default print-access-token >/dev/null 2>&1";
// gcloud fails the same way without a network; any answer from Google means there is one.
const GOOGLE_ANSWERS = "curl -s -m 5 -o /dev/null https://oauth2.googleapis.com/";

// One line that is the same on two machines only when both of gcloud's logins are.
export const FINGERPRINT = String.raw`{ gcloud auth print-refresh-token; cat "$HOME/.config/gcloud/application_default_credentials.json"; } 2>/dev/null | { sha256sum || shasum -a 256; } 2>/dev/null | cut -c1-64`;

// Gives the machine at ssh destination $1 this Mac's login, as `gcloud auth login --update-adc`
// there would. The token travels on stdin: an argument would show in the machine's process list.
export const SHARE = String.raw`account=$(gcloud config get account 2>/dev/null)
gcloud auth print-refresh-token 2>/dev/null | ssh -o BatchMode=yes "$1" "sh -lc 'gcloud auth activate-refresh-token $account'" >/dev/null 2>&1 || exit 1
ssh -o BatchMode=yes "$1" 'umask 077; mkdir -p ~/.config/gcloud && cat > ~/.config/gcloud/adc.new && mv ~/.config/gcloud/adc.new ~/.config/gcloud/application_default_credentials.json' < "$HOME/.config/gcloud/application_default_credentials.json"`;

export const SIGNED_IN_EVERYWHERE = { login: "signed-in", unshared: [] };

/** One round: this Mac's sign-in ("signed-in", "signed-out" or "offline") and, while it holds, the
 *  machines its login couldn't be copied to. */
export async function checkGcloud() {
  const login = await loginOfThisMac();
  if (login !== "signed-in") return { login, unshared: [] };
  return { login, unshared: await shareLogin() };
}

/** One browser click signs in gcloud and ADC; the next round copies the login on. */
export async function signIn() {
  await exec("gcloud", ["auth", "login", "--update-adc"], { timeout: 600000 });
}

/** What changed since the round before is a toast; being offline is not a change worth one. */
export function announce(before, now) {
  if (now.login === "signed-out" && before.login !== "signed-out") {
    notify({ title: "Google Cloud sign-in ran out", body: "Click to sign in again, here and on every machine.", level: "error", action: { name: SIGN_IN_COMMAND } });
  }
  if (now.login === "signed-in" && before.login === "signed-out") notify({ title: "Google Cloud is signed in again", level: "success" });
  for (const name of now.unshared.filter((name) => !before.unshared.includes(name))) {
    notify({ title: "gcloud login not copied", body: `${name} doesn't have this Mac's gcloud login.`, level: "error" });
  }
}

/** The shelf of a sign-in that ran out: the whole of it is the button. */
export function signInShelf(t, signingIn, onClick) {
  return v_flex().id("tree-gcloud-sign-in").flex_none().border_t(1).border_color(t.border).px(16).py(8).gap(2)
    .cursor_pointer().hover((s) => s.bg(t.hover)).on_click(onClick)
    .child(div().text_size(12).font_medium().text_color(t.blocked).child("Google Cloud sign-in ran out"))
    .child(div().text_size(11.5).text_color(t.blocked).child(signingIn ? "Waiting for your browser…" : "Click to sign in everywhere"));
}

export function unsharedShelf(t, unshared) {
  return v_flex().flex_none().border_t(1).border_color(t.border).px(16).py(8).gap(2)
    .child(div().text_size(12).font_medium().text_color(t.blocked).child("gcloud login not copied"))
    .children(unshared.map((name) => div().text_size(11.5).text_color(t.blocked).child(`${name} doesn't have this Mac's gcloud login`)));
}

async function loginOfThisMac() {
  if (await succeeds(SIGNED_IN)) return "signed-in";
  return (await succeeds(GOOGLE_ANSWERS)) ? "signed-out" : "offline";
}

async function shareLogin() {
  const here = await fingerprint(null);
  const unshared = [];
  for (const machine of await remoteMachines()) {
    if (!(await hasLogin(machine, here))) unshared.push(machine.name);
  }
  return unshared;
}

// True once the machine holds this Mac's login, copied now when it didn't.
async function hasLogin(machine, here) {
  const there = await fingerprint(machine.name);
  if (there === null) return true; // herdr shows a machine it can't reach
  if (there === here) return true;
  if (!machine.ssh) return false;
  await exec("sh", ["-lc", SHARE, "sh", machine.ssh], { timeout: 120000 });
  return (await fingerprint(machine.name)) === here;
}

// Null when the machine can't be asked.
async function fingerprint(on) {
  try {
    return (await exec("sh", ["-lc", FINGERPRINT], { on, timeout: 60000 })).stdout.trim();
  } catch {
    return null;
  }
}

async function succeeds(script) {
  try {
    return (await exec("sh", ["-lc", script], { timeout: 60000 })).code === 0;
  } catch {
    return false;
  }
}
