// The Claude accounts behind papulab's CLIProxyAPI at the foot of the sidebar: which one new
// sessions go to, and how much of its 5h, week and Fable week every account has spent.
import { div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { home } from "herdr";
import * as fs from "fs/promises";

// Red from here, as sketchybar's item; yellow on the way there.
const WARN_PCT = 70;
const FULL_PCT = 85;
const ICONS = "mods/workspace-chrome";

// The panel too: browsers force https on .dev, so not lab.putna.dev.
const PROXY = "http://papulab.tail0d6b22.ts.net";
// Anthropic throttles its usage endpoint; the tree asks every 30s.
const USAGE_EVERY_MS = 3 * 60000;
const MOST_BACKOFF_MS = 30 * 60000;

// Each account's last good usage and when it may be asked again, by auth index.
const known = new Map();
let shelf = [];

// Each proxy account and its usage, asked only when due; folded, only the account in use is
// asked. A failure keeps the last good shelf and usage.
export async function askAccounts(open) {
  if (shelf.length > 0 && !shelf.some((a) => (open || a.active) && isDue(a.index))) return shelf;
  try {
    const key = (await fs.readFile(`${home()}/.cli-proxy-api/management-key`, "utf8")).trim();
    const credentials = (await management(key, "GET", "/credentials")).files.filter((c) => c.provider === "claude");
    const inUse = nextInLine(credentials);
    shelf = await Promise.all(credentials.map(async (c) => {
      if ((open || c === inUse) && isDue(c.auth_index)) await refreshUsage(key, c.auth_index);
      return account(c, c === inUse, known.get(c.auth_index));
    }));
  } catch {
    // The last good shelf stays.
  }
  return shelf;
}

// Folded, the account in use alone, on the panel button's line; a click on it shows them all
// under their column heads, and a click on those folds it again.
export function accountsShelf(t, accounts, open, toggle) {
  const inUse = accounts.find((a) => a.active) ?? accounts[0];
  return v_flex().flex_none().border_t(1).border_color(t.border)
    .when(!open, (el) => el.child(foldedRow(t, inUse, toggle)))
    .when(open, (el) => el.child(tableView(t, accounts, toggle)));
}

// The button and name to the left, the numbers and the week's reset to the right, each as wide
// as its text; the sidebar's 16px inset on both sides, less the button's own padding at the left.
function foldedRow(t, a, toggle) {
  return h_flex().id("tree-accounts-folded").h(28).pl(16 - 4.5).pr(16).gap(4).items_center().text_size(12).text_color(t.dim)
    .cursor_pointer().hover((s) => s.bg(t.hover)).on_click(toggle)
    .child(panelButton(t).ml(0))
    .child(accountName(t, a).flex_1().min_w(0))
    .child(h_flex().flex_none().gap(6)
      .child(percent(t, a, a.fiveHours))
      .child(percent(t, a, a.week))
      .child(percent(t, a, a.fable))
      .child(div().whitespace_nowrap().child(shortReset(a.resetsAt))));
}

async function management(key, method, path, body) {
  const res = await fetch(`${PROXY}/v8/management${path}`, {
    method,
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) throw new Error(`${path}: ${res.status}`);
  return res.json();
}

function isDue(index) {
  return Date.now() >= (known.get(index)?.nextAt ?? 0);
}

async function refreshUsage(key, index) {
  const before = known.get(index) ?? { usage: null, stale: false, waitMs: 0, nextAt: 0 };
  known.set(index, afterReply(before, await askUsage(key, index)));
}

// A 429 holds the account off for longer each time, up to half an hour; a success starts over.
function afterReply(before, reply) {
  const now = Date.now();
  if (reply?.status_code === 200) return { usage: JSON.parse(reply.body), stale: false, waitMs: 0, nextAt: now + USAGE_EVERY_MS };
  if (reply?.status_code === 429) {
    const waitMs = Math.max(retryAfterMs(reply), Math.min(MOST_BACKOFF_MS, 2 * (before.waitMs || USAGE_EVERY_MS)));
    return { ...before, stale: true, waitMs, nextAt: now + waitMs };
  }
  return { ...before, stale: true, nextAt: now + USAGE_EVERY_MS };
}

// The proxy hands back Anthropic's headers as lists; Anthropic sends "Retry-After: 0" with its
// 429s, so this only ever lengthens the backoff.
function retryAfterMs(reply) {
  const seconds = Number(reply.header?.["Retry-After"]?.[0]);
  return Number.isFinite(seconds) ? seconds * 1000 : 0;
}

// The proxy calls Anthropic with the account's own token; null when the proxy can't be asked.
async function askUsage(key, index) {
  return management(key, "POST", "/requests/api-call", {
    auth_index: index,
    method: "GET",
    url: "https://api.anthropic.com/api/oauth/usage",
    header: { Authorization: "Bearer $TOKEN$", "anthropic-beta": "oauth-2025-04-20" },
  }).catch(() => null);
}

// Where a new session goes: the highest priority among accounts free to take it.
function nextInLine(credentials) {
  const free = credentials.filter((c) => trouble(c) === "");
  return free.reduce((best, c) => (best === null || priority(c) > priority(best) ? c : best), null);
}

function priority(credential) {
  return Number(credential.priority ?? 0);
}

function trouble(credential) {
  if (credential.disabled) return "off";
  if (credential.quota_blocked) return "blocked";
  if (credential.cooldowns.length > 0) return "cooling";
  return "";
}

// The Fable week beside the whole week: an account whose Fable is spent still has the rest of
// its week for other models. Usage the last ask failed to renew is the last good one, marked stale.
function account(credential, active, asked) {
  const usage = asked?.usage ?? null;
  const stale = asked?.stale ?? false;
  const fable = usage?.limits?.find((l) => l.kind === "weekly_scoped" && l.scope?.model?.display_name === "Fable");
  const windows = [
    usage?.five_hour && { label: "5h", pct: Math.round(usage.five_hour.utilization ?? 0), resetsAt: usage.five_hour.resets_at },
    usage?.seven_day && { label: "7d", pct: Math.round(usage.seven_day.utilization ?? 0), resetsAt: usage.seven_day.resets_at },
    fable && { label: "fable", pct: Math.round(fable.percent ?? 0), resetsAt: fable.resets_at },
  ].filter(Boolean);
  const find = (label) => windows.find((w) => w.label === label) ?? null;
  const noWeek = usage === null ? null : { label: "7d", pct: 0, resetsAt: null };
  return {
    index: credential.auth_index,
    name: accountLabel(credential),
    active,
    stale,
    trouble: usage === null ? "no usage" : trouble(credential) || (stale ? "stale" : ""),
    fiveHours: find("5h"),
    week: find("7d") ?? noWeek,
    fable: find("fable"),
    resetsAt: fullerWeek(find("7d"), find("fable"))?.resetsAt ?? null,
  };
}

// The week that frees the account when it resets: the fuller of the two.
function fullerWeek(week, fable) {
  return fable && (!week || fable.pct > week.pct) ? fable : week;
}

// An email's domain names the account in less room than the whole address.
function accountLabel(credential) {
  const label = credential.label ?? credential.email ?? credential.name;
  return label.includes("@") ? label.split("@")[1] : label;
}

// Its icon in line with the account names; a click on it doesn't also fold the shelf.
function panelButton(t) {
  return h_flex().id("tree-proxy-panel").size(22).ml(-5).flex_none().rounded(4).items_center().justify_center().cursor_pointer()
    .hover((s) => s.bg(t.input)).tooltip("Open the proxy's panel")
    .on_click((_e, cx) => { cx.stop_propagation(); cx.open_url(`${PROXY}/management.html`); })
    .child(svg(`${ICONS}/terminal.svg`).size(13).text_color(t.dim));
}

// Three columns of numbers and the fuller week's reset; each window's own reset on hovering its number.
function tableView(t, accounts, toggle) {
  return v_flex()
    .child(tableColumns(t.dim, h_flex().child(panelButton(t)), "5h", "7d", "Fable", "").id("tree-accounts-heads").h(24).text_size(11).cursor_pointer().hover((s) => s.bg(t.hover)).on_click(toggle))
    .children(accounts.map((a) => accountRow(t, a, accountName(t, a))));
}

function accountRow(t, a, name) {
  return tableColumns(t.dim, name, percent(t, a, a.fiveHours), percent(t, a, a.week), percent(t, a, a.fable), shortReset(a.resetsAt))
    .h(24).text_size(12).when(a.active, (el) => el.bg(t.selected));
}

function tableColumns(color, name, fiveHours, week, fable, resets) {
  return h_flex().px(16).gap(4).items_center().text_color(color)
    .child(name.flex_1().min_w(0))
    .child(fixedColumn(34, fiveHours))
    .child(fixedColumn(34, week))
    .child(fixedColumn(34, fable))
    .child(fixedColumn(44, resets));
}

// Sized for Maple Mono at 12px: "100%" in 34px, "Thu 13" in 44px, so a name like
// "pickitoo.com" keeps the rest of the sidebar's 280px.
function fixedColumn(width, content) {
  return div().w(width).flex_none().flex().justify_end().whitespace_nowrap().child(content);
}

function percent(t, a, w) {
  if (!w) return div().child("–");
  const said = w.resetsAt ? `${w.label} resets ${resetLabel(w.resetsAt)}` : `${w.label}: nothing spent`;
  return div().id(`tree-pct-${a.name}-${w.label}`).font_medium().text_color(a.stale ? t.dim : usageColor(t, w.pct))
    .tooltip(a.stale ? `Last known · ${said}` : said)
    .child(`${w.pct}%`);
}

function accountName(t, a) {
  return div().truncate().text_color(a.active ? t.accent : t.muted).when(a.active, (d) => d.font_medium())
    .child(a.trouble === "" ? a.name : `${a.name} · ${a.trouble}`);
}

function usageColor(t, pct) {
  return pct >= FULL_PCT ? t.ansi1 : pct >= WARN_PCT ? t.ansi3 : t.ansi2;
}

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

// The reset in a column's room: "in 5h", or the weekday and hour ("Thu 13").
function shortReset(resetsAt) {
  return resetsAt ? resetLabel(resetsAt).replace(/:00$/, "") : "";
}

// Within a day, how long; else the weekday and hour it resets, in local time. Reset times sit
// a moment off the hour (05:59:59.9), so it's the nearest hour.
function resetLabel(resetsAt) {
  const at = new Date(Date.parse(resetsAt) + 30 * 60000);
  const hours = (at.getTime() - Date.now()) / 3600000;
  if (hours < 24) return `in ${Math.max(1, Math.ceil(hours))}h`;
  return `${WEEKDAYS[at.getDay()]} ${String(at.getHours()).padStart(2, "0")}:00`;
}
