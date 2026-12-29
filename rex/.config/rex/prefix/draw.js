// What herdr's popup of the prefix's keys draws (prefixPopup in mods/keys/main.js), in a terminal's cells: every group at
// once, in columns, the keys in the accent colour.
import { cut, widthOf } from "../linear/screen.js";

// The groups of each column, top to bottom.
const COLUMNS = [["Tabs", "Spaces"], ["Panes"], ["Agent", "Review"], ["Git & links", "App"]];
const EDGE = 2, TITLE_AT = 1, GROUPS_AT = 3;
const GAP = 1;
// Of the line that is searched in, in points.
const SEARCH_HEIGHT = 28, SEARCH_ROUND = 7;
const PLACEHOLDER = "search the keys after ctrl+\\";

export function drawKeys(s, t, groups, search) {
  if (search) searchLine(s, t, search);
  else s.text(EDGE, TITLE_AT, "ctrl+\\  then…", { color: t.foreground, bold: true });
  const columns = COLUMNS.map((names) => names.map((name) => ({ name, rows: rowsOf(groups.find((group) => group.name === name)) })));
  const keyWidth = widest(columns.flat(), "shown") + GAP;
  const widths = columns.map((column) => keyWidth + widest(column, "says"));
  const between = Math.floor((s.columns - 2 * EDGE - sum(widths)) / (columns.length - 1));
  columns.forEach((column, i) => drawColumn(s, t, EDGE + sum(widths.slice(0, i)) + i * Math.max(GAP, between), keyWidth, column, queryOf(search)));
}

// The first key of every row the search leaves, in the order they are shown.
export function matchingKeys(groups, typed) {
  const rows = COLUMNS.flat().flatMap((name) => rowsOf(groups.find((group) => group.name === name)));
  return rows.filter((row) => matches(row, typed.toLowerCase())).map((row) => row.keys[0]);
}

function drawColumn(s, t, x, keyWidth, column, query) {
  let y = GROUPS_AT;
  for (const { name, rows } of column) {
    const left = rows.filter((row) => matches(row, query));
    if (left.length === 0) continue;
    s.text(x, y++, name, { color: t.dim });
    for (const row of left) {
      s.text(x, y, row.shown, { color: t.accent, bold: true });
      s.text(x + keyWidth, y++, cut(row.says, s.columns - x - keyWidth), { color: t.muted });
    }
    y++;
  }
}

// Keys that say the same share a row, and a long run shows as its ends ("1…9").
function rowsOf(group) {
  return [...Map.groupBy(group.keys, (key) => key.says)].map(([says, same]) => {
    const keys = same.map(({ key }) => key);
    return { says, keys, shown: keys.length > 3 ? `${keys[0]}…${keys.at(-1)}` : keys.join(" ") };
  });
}

function matches(row, query) {
  return row.says.toLowerCase().includes(query) || row.keys.some((key) => key.toLowerCase().includes(query));
}

const queryOf = (search) => search?.value().toLowerCase() ?? "";
const widest = (column, part) => Math.max(...column.flatMap(({ rows }) => rows.map((row) => widthOf(row[part]))));
const sum = (numbers) => numbers.reduce((total, number) => total + number, 0);

// Two cards, one within the other, are its border.
function searchLine(s, t, search) {
  const { cell } = s;
  const middle = (TITLE_AT + 0.5) * cell.height, left = EDGE * cell.width - cell.width, right = (s.columns - EDGE + 1) * cell.width;
  const [top, bottom] = [middle - SEARCH_HEIGHT / 2, middle + SEARCH_HEIGHT / 2];
  s.card(left, top, right, bottom, t.accent, SEARCH_ROUND, 1);
  s.card(left + 1, top + 1, right - 1, bottom - 1, t.background, SEARCH_ROUND - 1, 2);
  const typed = search.value();
  s.text(EDGE, TITLE_AT, typed || PLACEHOLDER, { color: typed ? t.foreground : t.dim });
  s.cursor = { x: EDGE + widthOf([...typed].slice(0, search.at).join("")), y: TITLE_AT };
}
