-- The foot of the tree: what the shelves tell (shelves.lua), a line or a few for each that has something to say.
local look = require("tree.look")
local shelves = require("tree.shelves")

local M = {}

local COLORS, ICONS, EDGE = look.COLORS, look.ICONS, look.EDGE

local function chevron(open)
  return { color = COLORS.dim, text = open and ICONS.open or ICONS.closed }
end

-- does: what a click on the line does, as sidebar.lua names it. about: with what.
local function line(does, about, spans, right)
  return { row = { kind = "foot", does = does, about = about }, spans = { { COLORS.border, EDGE }, table.unpack(spans) }, right = right }
end

local function lines_of(shelves_told, field, value)
  local found = {}
  for _, one in ipairs(shelves_told or {}) do
    if one[field] == value then found[#found + 1] = one end
  end
  return found
end

local function failing(told)
  local found = {}
  for _, one in ipairs(lines_of(told.reviews, "list", "mine")) do
    if one.failing ~= "" then found[#found + 1] = one end
  end
  return found
end

-- Those a click on "Reviews" offers.
function M.to_look_at(told)
  local all = lines_of(told.reviews, "list", "waiting")
  for _, one in ipairs(failing(told)) do all[#all + 1] = one end
  return all
end

-- For all the words; a narrower tree says it shorter.
local WIDE_ENOUGH = 40

local function reviews_lines(told, width)
  local waiting, red, right = #lines_of(told.reviews, "list", "waiting"), #failing(told), {}
  local has_room = width >= WIDE_ENOUGH
  if waiting + red == 0 then return {} end
  if red > 0 then right[#right + 1] = { color = COLORS.blocked, text = red .. " failing" } end
  if waiting > 0 then right[#right + 1] = { color = COLORS.text, text = waiting .. (has_room and " to review" or " waiting") } end
  return { line("reviews", nil, { { COLORS.dim, ICONS.pull_request .. "  Reviews" } }, right) }
end

local MOST_LISTED = 10

-- claimed: { ["#number title"] = true } of the pull requests of the projects' chats.
local function loose_lines(told, claimed, open, width)
  local loose = {}
  for _, one in ipairs(lines_of(told.reviews, "list", "mine")) do
    if not claimed["#" .. one.number .. " " .. one.title] then loose[#loose + 1] = one end
  end
  if #loose == 0 then return {} end
  local right = { { color = COLORS.text, text = tostring(#loose) }, chevron(open) }
  local name = ICONS.pull_request .. (width >= WIDE_ENOUGH and "  Pull requests in no project" or "  PRs in no project")
  local lines = { line("fold", "loose_pull_requests", { { COLORS.dim, name } }, right) }
  for i = 1, open and math.min(#loose, MOST_LISTED) or 0 do
    local number = "#" .. loose[i].number .. " "
    lines[#lines + 1] = line("open", loose[i].url, { { COLORS.dim, number }, { COLORS.text, look.fit(loose[i].title, look.room(width) - #number) } })
  end
  return lines
end

-- As sketchybar's item: yellow on the way to red.
local WARNS_AT, FULL_AT = 70, 85

local function spent_color(percent)
  if percent >= FULL_AT then return COLORS.failing end
  return percent >= WARNS_AT and COLORS.changes or COLORS.done
end

-- Four cells, of which "100%" alone takes all.
local function percent_span(account, percent)
  local number = tonumber(percent)
  if not number then return { COLORS.dim, "   –" } end
  return { account.stale and COLORS.dim or spent_color(number), ("%3d%%"):format(number) }
end

-- The week that frees the account when it resets is the fuller of the two.
local function resets_at(account)
  local fable_is_fuller = (tonumber(account.fable) or -1) > (tonumber(account.week) or 0)
  return tonumber(fable_is_fuller and account.fable_reset or account.week_reset)
end

-- "in 5h", or the weekday and hour: "Thu 13". Resets sit a moment off the hour, so to the nearest.
local function reset_text(at, now)
  if not at then return "" end
  local hours = (at + 1800 - now) / 3600
  return hours < 24 and "in " .. math.max(1, math.floor(hours)) .. "h" or os.date("%a %H", at + 1800)
end

-- Beside the name: three percents, a space, the reset.
local NUMBERS_WIDTH = 3 * 4 + 1 + 6

local function padded(text, width)
  local shown = look.fit(text, width)
  return shown .. (" "):rep(width - rex.text.width(shown))
end

local function name_width(width)
  return look.room(width) - NUMBERS_WIDTH
end

local function account_line(account, width, now)
  local trouble = account.trouble ~= "" and account.trouble or account.stale and "stale" or nil
  local name = padded(account.name .. (trouble and " · " .. trouble or ""), name_width(width))
  return line("accounts", nil, {
    { account.in_use ~= "" and COLORS.working or COLORS.muted, name },
    percent_span(account, account.five_hours), percent_span(account, account.week), percent_span(account, account.fable),
    { COLORS.dim, (" %6s"):format(reset_text(resets_at(account), now)) },
  })
end

local function accounts_head(width)
  local page = { color = COLORS.dim, text = ICONS.terminal .. " ", button = "open_proxy" }
  return line("accounts", nil, { { COLORS.dim, padded("Accounts", name_width(width)) .. "  5h  7d Fab" } }, { page })
end

local function accounts_lines(told, open, width, now)
  local lines = {}
  for _, account in ipairs(told.accounts or {}) do
    if open or account.in_use ~= "" then lines[#lines + 1] = account_line(account, width, now) end
  end
  if open and #lines > 0 then table.insert(lines, 1, accounts_head(width)) end
  return lines
end

local function red(does, about, text, width)
  return line(does, about, { { COLORS.blocked, look.fit(text, look.room(width)) } })
end

local function gcloud_lines(told, state, width)
  local lines = {}
  for i, one in ipairs(told.gcloud or {}) do
    if one.said == "signed-out" then
      local how = shelves.is_signing_in(state) and "Waiting for your browser…" or "Click to sign in again"
      lines = { red("sign_in", nil, "Google Cloud sign-in ran out", width), red("sign_in", nil, how, width) }
    elseif i > 1 then
      lines[#lines + 1] = red("nothing", nil, "gcloud login not copied to " .. one.said, width)
    end
  end
  return lines
end

local function sync_lines(told, width)
  local problems = shelves.sync_problems(told.sync)
  if #problems == 0 then return {} end
  local lines = { red("nothing", nil, "Atuin sync is broken", width) }
  for _, one in ipairs(problems) do lines[#lines + 1] = red("nothing", nil, one.machine .. ": " .. one.problem, width) end
  return lines
end

-- context: { state = shelves.lua's, claimed, toggled, width, now }.
function M.lines(context)
  local state, width = context.state, context.width
  if width < look.NARROWER_THAN then return {} end
  local lines = {}
  for _, shelf in ipairs({
    sync_lines(state.told, width), gcloud_lines(state.told, state, width),
    loose_lines(state.told, context.claimed, context.toggled.loose_pull_requests == true, width),
    reviews_lines(state.told, width), accounts_lines(state.told, state.all_accounts, width, context.now),
  }) do
    if #shelf > 0 then lines[#lines + 1] = look.border(width) end
    for _, one in ipairs(shelf) do lines[#lines + 1] = one end
  end
  return lines
end

return M
