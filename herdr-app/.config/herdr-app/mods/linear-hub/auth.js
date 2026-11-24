// Linear sign-in: OAuth with PKCE through our own Linear app (public client, no secret), the
// tokens kept in the login keychain and refreshed before they expire.

import { Buffer } from "buffer";
import { createHash, randomBytes } from "crypto";
import { writeFile } from "fs/promises";
import { URLSearchParams } from "url";
import { exec, appHome } from "herdr";

export const CLIENT_ID = "f637fc7d7d2ee7e81c4118fffde602ac";
export const CALLBACK_PORT = 47822;
const REDIRECT_URI = `http://localhost:${CALLBACK_PORT}/callback`;
const CANCEL_URL = `http://127.0.0.1:${CALLBACK_PORT}/cancel`;
const AUTHORIZE_URL = "https://linear.app/oauth/authorize";
const TOKEN_URL = "https://api.linear.app/oauth/token";
const REVOKE_URL = "https://api.linear.app/oauth/revoke";
const SCOPES = "read,write";
const KEYCHAIN_SERVICE = "linear-hub";
const KEYCHAIN_ACCOUNT = "oauth";
const SIGN_IN_SECONDS = 300;
// Refreshed this long before Linear's expiry, so a request never carries a dying token.
const EXPIRY_MARGIN_MS = 5 * 60 * 1000;
// What Linear's access tokens last when its answer doesn't say.
const DEFAULT_LIFETIME_SECONDS = 24 * 3600;

export class SignedOut extends Error {}

// Opens Linear's consent page and waits for its redirect; resolves once the tokens are stored.
export async function signIn(openUrl) {
  const pkce = makePkce();
  const state = base64url(randomBytes(16));
  await cancelStaleListener();
  const callback = waitForCallback();
  openUrl(authorizeUrl(pkce.challenge, state));
  const params = new URLSearchParams(await callback);
  if (params.get("state") !== state) throw new Error("that answer was for another sign-in; try again");
  if (params.get("error")) throw new Error(`Linear refused the sign-in: ${params.get("error")}`);
  const tokens = await postToken({ grant_type: "authorization_code", code: params.get("code"), redirect_uri: REDIRECT_URI, client_id: CLIENT_ID, code_verifier: pkce.verifier });
  await storeTokens(tokens);
}

// A usable access token: the stored one, or a refreshed one. Throws SignedOut when there is none.
export async function accessToken() {
  if (!known) known = await keychainRead();
  if (!known) throw new SignedOut("not connected to Linear");
  if (isFresh(known)) return known.access_token;
  if (!refreshing) refreshing = refresh().finally(() => { refreshing = null; });
  return refreshing;
}

// Linear answered 401 to the token we hold: read the keychain again before the next request.
export function forgetKnownTokens() {
  known = null;
}

// Ends the grant at Linear, then forgets the tokens.
export async function signOut() {
  const access = await accessToken();
  const token = known.refresh_token ?? access;
  const hint = known.refresh_token ? "refresh_token" : "access_token";
  const res = await fetch(REVOKE_URL, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded", Authorization: `Bearer ${access}` }, body: form({ token, token_type_hint: hint }) });
  if (!res.ok) throw new Error(`Linear wouldn't revoke the sign-in (HTTP ${res.status})`);
  await exec("security", ["delete-generic-password", "-s", KEYCHAIN_SERVICE, "-a", KEYCHAIN_ACCOUNT]);
  known = null;
}

export function makePkce(verifier = base64url(randomBytes(32))) {
  return { verifier, challenge: base64url(createHash("sha256").update(verifier).digest()) };
}

export function authorizeUrl(challenge, state) {
  const query = form({ client_id: CLIENT_ID, redirect_uri: REDIRECT_URI, response_type: "code", scope: SCOPES, state, code_challenge: challenge, code_challenge_method: "S256", prompt: "consent" });
  return `${AUTHORIZE_URL}?${query}`;
}

// The tokens this copy last saw, and the refresh under way (one at a time: Linear's refresh
// tokens are spent by use).
let known = null;
let refreshing = null;

function isFresh(tokens) {
  return tokens.expires_at - Date.now() > EXPIRY_MARGIN_MS;
}

// Another copy of the mod may have refreshed already, so the keychain is read first.
async function refresh() {
  known = await keychainRead();
  if (!known?.refresh_token) throw new SignedOut("the Linear sign-in ran out; connect again");
  if (isFresh(known)) return known.access_token;
  const next = await postToken({ grant_type: "refresh_token", refresh_token: known.refresh_token, client_id: CLIENT_ID });
  await storeTokens(next);
  return next.access_token;
}

async function storeTokens(tokens) {
  await keychainWrite(tokens);
  known = tokens;
}

// Linear's token endpoint; a refused grant means only a new sign-in helps.
async function postToken(fields) {
  const res = await fetch(TOKEN_URL, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: form(fields) });
  const body = await res.json().catch(() => ({}));
  if (body.error === "invalid_grant") throw new SignedOut("Linear ended the sign-in; connect again");
  if (!res.ok || !body.access_token) throw new Error(`Linear's token endpoint: ${body.error_description ?? body.error ?? `HTTP ${res.status}`}`);
  const lifetime = body.expires_in ?? DEFAULT_LIFETIME_SECONDS;
  return { access_token: body.access_token, refresh_token: body.refresh_token ?? fields.refresh_token, expires_at: Date.now() + lifetime * 1000 };
}

// Mods can't listen on a port, so a one-shot python server catches the redirect. It answers on
// IPv4 and IPv6 because browsers resolve localhost either way, and prints the query string.
// /cancel ends it with nothing printed.
const LISTENER = String.raw`
import http.server, socket, sys, time
class Server(http.server.HTTPServer):
    address_family = socket.AF_INET6
    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path, _, query = self.path.partition("?")
        if path not in ("/callback", "/cancel"):
            self.send_response(404); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.server.answered = True
        if path == "/cancel": return
        self.wfile.write(b"<p style='font:16px system-ui;margin:3em'>Linear is connected. You can close this tab.</p>")
        print(query, flush=True)
    def log_message(self, *args): pass
def listen(tries):
    # A listener that was just cancelled may still be letting go of the port.
    for left in reversed(range(tries)):
        try: return Server(("::", int(sys.argv[1])), Handler)
        except OSError:
            if not left: raise
            time.sleep(0.1)
server = listen(30)
server.answered = False
server.timeout = 1
for _ in range(int(sys.argv[2])):
    server.handle_request()
    if server.answered: break
`;

async function waitForCallback() {
  const r = await exec("python3", ["-c", LISTENER, String(CALLBACK_PORT), String(SIGN_IN_SECONDS)], { timeout: (SIGN_IN_SECONDS + 10) * 1000 });
  if (r.code !== 0) throw new Error(`sign-in listener: ${r.stderr.trim().split("\n").pop() || `exit ${r.code}`}`);
  if (!r.stdout.trim()) throw new Error("the sign-in was cancelled or timed out; try again");
  return r.stdout.trim();
}

// A sign-in abandoned earlier (the hub was closed) still holds the port for up to five minutes.
async function cancelStaleListener() {
  await fetch(CANCEL_URL).catch(() => null);
}

async function keychainRead() {
  const r = await exec("security", ["find-generic-password", "-s", KEYCHAIN_SERVICE, "-a", KEYCHAIN_ACCOUNT, "-w"]);
  if (r.code !== 0) return null;
  try {
    return JSON.parse(r.stdout.trim());
  } catch {
    return null;
  }
}

// `security -i` reads the secret from a file in a private folder, never from argv, which any
// local user can read with ps. It exits 0 even when its command fails, so its output is checked.
async function keychainWrite(tokens) {
  const dir = `${appHome()}/linear-hub`;
  const file = `${dir}/keychain-command`;
  const hex = Buffer.from(JSON.stringify(tokens)).toString("hex");
  const command = `add-generic-password -U -s ${KEYCHAIN_SERVICE} -a ${KEYCHAIN_ACCOUNT} -l "Linear (herdr-app)" -X ${hex}\n`;
  await exec("sh", ["-c", 'mkdir -p "$1" && chmod 700 "$1"', "sh", dir]);
  await writeFile(file, command);
  const r = await exec("sh", ["-c", 'security -i < "$1"; status=$?; rm -f "$1"; exit $status', "sh", file]);
  if (r.code !== 0 || /returned/.test(r.stdout + r.stderr)) throw new Error(`keychain write failed: ${(r.stdout + r.stderr).trim()}`);
}

function form(fields) {
  return new URLSearchParams(fields).toString();
}

function base64url(bytes) {
  return Buffer.from(bytes).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
