// Where the mouse is, as macOS knows it, and when it was last pressed; Rex tells a pane neither of the click that gives
// it focus. pane.pl runs it: osascript -l JavaScript pointer.js CELL_WIDTH CELL_HEIGHT [COLUMNS], the size in
// pixels; so many columns when the pane is the window's rightmost, else it is the leftmost.
// Prints "x y seconds": the cell of that pane, the first being 1 1, and how long ago the press was.
// Prints nothing when the mouse is over no window of Rex.
ObjC.import('AppKit')
ObjC.import('CoreGraphics')

// In points, from the window's corner to its leftmost pane's first cell, with the toolbar above and compact panes.
const TO_FIRST_CELL = { x: 8, y: 44 }

function run([cellWidth, cellHeight, columns]) {
  const mouse = $.CGEventGetLocation($.CGEventCreate(null))
  const window = windowUnder(mouse)
  if (!window || window.kCGWindowOwnerName !== 'Rex') return
  const { X, Y, Width } = window.kCGWindowBounds
  const scale = scaleAt(mouse)
  const left = columns ? Width - TO_FIRST_CELL.x - columns * cellWidth / scale : TO_FIRST_CELL.x
  const column = Math.floor((mouse.x - X - left) / (cellWidth / scale)) + 1
  const row = Math.floor((mouse.y - Y - TO_FIRST_CELL.y) / (cellHeight / scale)) + 1
  const pressed = $.CGEventSourceSecondsSinceLastEventType($.kCGEventSourceStateCombinedSessionState, $.kCGEventLeftMouseDown)
  return `${column} ${row} ${pressed.toFixed(3)}`
}

function windowUnder(point) {
  const shown = $.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements
  const windows = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(shown, 0)))
  return windows.find((window) => window.kCGWindowLayer === 0 && isInside(point, window.kCGWindowBounds))
}

function isInside(point, { X, Y, Width, Height }) {
  return point.x >= X && point.x < X + Width && point.y >= Y && point.y < Y + Height
}

// AppKit counts up from the first screen's bottom, CoreGraphics down from its top.
function scaleAt(point) {
  const screens = ObjC.unwrap($.NSScreen.screens)
  const top = screens[0].frame.size.height
  const screen = screens.find(({ frame: { origin, size } }) =>
    isInside(point, { X: origin.x, Y: top - origin.y - size.height, Width: size.width, Height: size.height }))
  return screen ? screen.backingScaleFactor : 1
}
