#!/usr/bin/env python3
# Draws a block of a reply: draw.py mermaid|html ROOM < source
# Prints { page, picture, width, height }: a page of it for a browser, a picture of that page at two pixels a point, and
# its size in points. HTML is laid out in ROOM points. Fails when the source cannot be drawn.
# draw.py --browser prints the browser it draws with, or fails. setup.sh gets what it needs.
import glob, hashlib, html, json, os, re, secrets, subprocess, sys, tempfile, time

HOME = os.path.expanduser("~")
HERE = os.path.dirname(os.path.realpath(__file__))
DRAWINGS = f"{HOME}/.cache/claude-answers"
MERMAID = f"{HOME}/.local/share/claude-answers/mermaid.js"
# A machine may share its browsers (PLAYWRIGHT_BROWSERS_PATH), in a folder where setup.sh can't add one.
SHARED = os.environ.get("PLAYWRIGHT_BROWSERS_PATH", f"{HOME}/.cache/ms-playwright")
BROWSERS = [
    f"{SHARED}/chromium_headless_shell-*/*/*headless*shell",
    f"{HOME}/Library/Caches/ms-playwright/chromium_headless_shell-*/*/*headless*shell",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
]
# Its sandbox needs rights Linux seldom gives; RULES keep what is drawn from running anything.
SANDBOX = ["--no-sandbox"] if sys.platform == "linux" else []
DAYS_KEPT = 30
WIDEST_HTML = 1000

# What Claude writes may come of something it read, and is drawn unasked: it runs no script and loads nothing.
RULES = "default-src 'none'; style-src 'unsafe-inline'; img-src data:; form-action 'none'; base-uri 'none'"
# Ours do run while it is laid out. New each time, so that what is drawn can't name it.
NONCE = secrets.token_hex(16)
OUR_SCRIPTS = f"; script-src 'nonce-{NONCE}'"

# The roles a diagram's boxes can have (HOW_TO_DRAW in hooks/drawing.tsx): { line, fill }.
ROLES = {
    "engine": ("#89b4fa", "#24304a"), "data": ("#a6e3a1", "#26382f"), "outside": ("#fab387", "#40302a"),
    "contract": ("#cba6f7", "#352c48"), "bad": ("#f38ba8", "#412631"), "wait": ("#f9e2af", "#3d3829"),
}
WITH_ROLES = ("flowchart", "graph", "stateDiagram-v2")
THEME = {
    "startOnLoad": False, "securityLevel": "strict", "theme": "base", "fontFamily": "-apple-system, sans-serif",
    "flowchart": {"curve": "basis", "nodeSpacing": 34, "rankSpacing": 46, "padding": 12, "subGraphTitleMargin": {"top": 4, "bottom": 18}},
    "sequence": {"mirrorActors": False, "messageMargin": 34, "actorMargin": 60, "useMaxWidth": False},
    "themeVariables": {
        "darkMode": True, "fontSize": "14px", "background": "#1e1e2e", "edgeLabelBackground": "#1e1e2e",
        "primaryColor": "#2b2c3f", "primaryTextColor": "#cdd6f4", "primaryBorderColor": "#6c7086",
        "secondaryColor": "#313244", "tertiaryColor": "#181825", "tertiaryTextColor": "#a6adc8", "tertiaryBorderColor": "#45475a",
        "lineColor": "#9399b2", "clusterBkg": "#181825", "clusterBorder": "#45475a", "transitionColor": "#9399b2",
        "actorBkg": "#24304a", "actorBorder": "#89b4fa", "actorTextColor": "#cdd6f4", "actorLineColor": "#45475a",
        "signalColor": "#a6adc8", "signalTextColor": "#cdd6f4", "activationBkgColor": "#45475a", "activationBorderColor": "#89b4fa",
        "labelBoxBkgColor": "#352c48", "labelBoxBorderColor": "#cba6f7", "labelTextColor": "#cdd6f4", "loopTextColor": "#cba6f7",
        "noteBkgColor": "#3d3829", "noteBorderColor": "#f9e2af", "noteTextColor": "#f9e2af",
    },
}
# The title tells the size once all is laid out.
TELL_SIZE = """
function tellSize() {
  for (const drawing of document.querySelectorAll('.mermaid svg')) {
    drawing.style.width = drawing.viewBox.baseVal.width + 'px'
    drawing.style.maxWidth = 'none'
  }
  const { width, height } = document.getElementById('all').getBoundingClientRect()
  document.title = `size ${Math.ceil(width)} ${Math.ceil(height)}`
}
"""


def main():
    if sys.argv[1:] == ["--browser"]:
        return print(browser())
    language, room = sys.argv[1], min(int(sys.argv[2]), WIDEST_HTML)
    print(drawing_of(language, room, sys.stdin.read()))


def drawing_of(language, room, source):
    name = name_of(language, room, source)
    if not os.path.exists(f"{name}.json"):
        forget_old_ones()
        content, width, height = laid_out(language, room, source)
        write(f"{name}.html", page(content, language, room))
        take_picture(f"{name}.html", f"{name}.png", width, height)
        write(f"{name}.json", json.dumps({"page": f"{name}.html", "picture": f"{name}.png", "width": width, "height": height}))
    return read(f"{name}.json")


# The same drawing is made once: a reply is drawn again whenever its pane changes width.
def name_of(language, room, source):
    made_by = read(__file__) + read(f"{HERE}/page.css")
    width = str(room) if language == "html" else ""
    return f"{DRAWINGS}/{hashlib.sha256((made_by + language + width + source).encode()).hexdigest()[:16]}"


def forget_old_ones():
    os.makedirs(DRAWINGS, mode=0o700, exist_ok=True)
    for path in glob.glob(f"{DRAWINGS}/*"):
        if time.time() - os.path.getmtime(path) > DAYS_KEPT * 86400:
            os.remove(path)


# Its content as the browser made it, without a script, and its size.
def laid_out(language, room, source):
    content = {"mermaid": diagram, "html": fragment}[language](source)
    with tempfile.NamedTemporaryFile("w", suffix=".html", encoding="utf-8") as draft:
        draft.write(page(f"{content}<!--end-->", language, room, OUR_SCRIPTS))
        draft.flush()
        made = browse(draft.name, "--window-size=1000,900", "--dump-dom")
    size = re.search(r"<title>size (\d+) (\d+)</title>", made)
    if not size:
        sys.exit("It could not be drawn.")
    drawn = made[made.index('<div id="all">') + len('<div id="all">'):made.index("<!--end-->")]
    return re.sub(r"<script\b.*?</script>", "", drawn, flags=re.S), int(size[1]), int(size[2])


def diagram(source):
    if source.split(None, 1)[0] in WITH_ROLES:
        source += "\n" + "\n".join(f"classDef {role} fill:{fill},stroke:{line},color:#cdd6f4" for role, (line, fill) in ROLES.items())
    run = f"mermaid.initialize({json.dumps(THEME)}); mermaid.run().then(tellSize)"
    return f'<pre class="mermaid">{html.escape(source)}</pre>{script("", MERMAID)}{script(TELL_SIZE + run)}'


# A meta tag could send the browser elsewhere, whatever RULES say.
def fragment(source):
    return re.sub(r"<(?=\s*meta\b)", "&lt;", source, flags=re.I) + script(TELL_SIZE + "tellSize()")


def script(text, path=None):
    return f'<script nonce="{NONCE}"{f" src={chr(34)}file://{path}{chr(34)}" if path else ""}>{text}</script>'


def page(content, language, room, scripts=""):
    width = f"#all {{ width: {room}px }}" if language == "html" else ""
    return (f'<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="{RULES}{scripts}">'
            f'<style>{read(f"{HERE}/page.css")}{width}</style></head><body><div id="all">{content}</div></body></html>')


def take_picture(path, picture, width, height):
    browse(path, f"--window-size={width},{height}", "--force-device-scale-factor=2", "--hide-scrollbars", f"--screenshot={picture}")
    if not os.path.exists(picture):
        sys.exit("The browser took no picture.")


def browse(path, *asked):
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
        command = [browser(), "--headless", f"--user-data-dir={profile}", "--no-first-run", "--host-resolver-rules=MAP * ~NOTFOUND",
                   "--virtual-time-budget=3000", *SANDBOX, *asked, f"file://{path}"]
        return subprocess.run(command, capture_output=True, text=True, timeout=20).stdout


def browser():
    found = [path for pattern in BROWSERS for path in sorted(glob.glob(pattern), reverse=True)]
    return found[0] if found else sys.exit("There is no browser to draw with: setup.sh gets one.")


def read(path):
    with open(path, encoding="utf-8") as file:
        return file.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as file:
        file.write(text)


main()
