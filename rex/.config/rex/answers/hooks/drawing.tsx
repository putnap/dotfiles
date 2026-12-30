// A reply's ```mermaid, ```html and ```cards blocks, drawn in their place: cards as text, the others as a picture that
// draw/draw.py makes.
import type { EngineInterface, RenderInput, RenderSurface } from 'claude-code'

export type Site = RenderInput<'AssistantMessage', 'terminal'> | RenderInput<'CodeBlock', 'terminal'>
export type Part = { language: string; source: string }
type Drawing = { page: string; picture: string; width: number; height: number }
type Card = { color: string; title: string; text: string }
type Size = { width: number; height: number }

export const DRAWN = ['mermaid', 'html', 'cards']

export const HOW_TO_DRAW = `# Drawings in a reply
In this terminal a top-level fenced \`\`\`mermaid block in your reply is drawn as a picture in its place, and a \`\`\`cards block as coloured cards of real text. Draw when a flow, a sequence or how parts connect is easier to see than to read; a short answer needs no drawing. A picture's text cannot be selected, so everything that is no diagram stays text.

mermaid: flowchart, sequenceDiagram or stateDiagram-v2, at most about 9 nodes, short labels, \`flowchart LR\` only with 5 columns or fewer, else TB. Quote labels holding brackets or punctuation. No line may pass behind a box: use subgraphs, or name a box twice. In a flowchart mark a node's role with a class, already defined (never write classDef or style): \`:::engine\` blue, \`:::data\` green (stores), \`:::outside\` orange (outside systems), \`:::contract\` purple, \`:::bad\` red, \`:::wait\` yellow.

cards: for a handful of parts, each with a name and what it is for. A card is a line \`role: Name\` (the roles above) and then its text on one line; an empty line between cards. Plain text only.

Anything with rows and columns is an ordinary markdown table, with short cells.

An \`\`\`html block (a fragment; it runs no script and loads nothing) is drawn as a picture too: only for a chart, or when asked for a page or a mock-up.`

const FENCE = /^(?<marks>`{3,}|~{3,})(?<language>[^\n]*)\n(?<source>[\s\S]*?)^\k<marks>[`~]*[ \t]*$/gm
// The same colours as ROLES in draw/draw.py.
const COLORS: Record<string, string> = {
  engine: '#89b4fa', data: '#a6e3a1', outside: '#fab387', contract: '#cba6f7', bad: '#f38ba8', wait: '#f9e2af',
}
const WIDEST = 200
const TALLEST = 255

// This machine can draw (draw/setup.sh found out), and the terminal shows pictures.
export async function canDraw($: EngineInterface): Promise<boolean> {
  const ready = `${await $.env.get('HOME')}/.local/share/claude-answers/ready`
  const found = await $.fs.stat(ready).catch(() => undefined)
  return found !== undefined && showsPictures($)
}

// Rex, Herdr, Ghostty and Kitty do; Neovim and tmux inside them do not.
async function showsPictures($: EngineInterface): Promise<boolean> {
  if ((await $.env.get('NVIM')) || (await $.env.get('TMUX'))) return false
  if ((await $.env.get('REX_BLOCK')) || (await $.env.get('HC_TERMINAL_ID'))) return true
  return (await $.env.get('TERM_PROGRAM')) === 'ghostty' || (await $.env.get('TERM')) === 'xterm-kitty'
}

// A reply's text and its drawn blocks, in order; text has the language ''.
export function partsOf(reply: string): Part[] {
  const parts: Part[] = []
  let at = 0
  for (const fence of reply.matchAll(FENCE)) {
    const language = fence.groups!.language!.trim()
    if (!DRAWN.includes(language)) continue
    parts.push({ language: '', source: reply.slice(at, fence.index) })
    parts.push({ language, source: fence.groups!.source! })
    at = fence.index + fence[0].length
  }
  parts.push({ language: '', source: reply.slice(at) })
  return parts.filter(part => part.source.trim() !== '')
}

export async function drawn($: EngineInterface, e: Site, part: Part, key: string) {
  if (part.language === 'cards') return cards($, e, part.source)
  const cell = (await $.state.get({ plugin: 'engine', key: 'cellPixels' } as const)).value ?? { width: 16, height: 34 }
  const point = pointIn(cell)
  const columns = Math.min(WIDEST, (e.viewport?.columns ?? 100) - 6)
  const drawing = await drawingOf($, part, Math.floor(columns / point.width))
  return drawing ? picture($, e, part, key, drawing, sizeInCells(drawing, point, columns)) : source($, e, part)
}

// A point is two pixels on a sharp screen, whose cells are tall. In cells:
function pointIn(cell: Size): Size {
  const pixels = cell.height >= 26 ? 2 : 1
  return { width: pixels / cell.width, height: pixels / cell.height }
}

function sizeInCells(drawing: Drawing, point: Size, room: number): Size {
  const width = drawing.width * point.width
  const height = drawing.height * point.height
  const shrink = Math.min(1, room / width, TALLEST / height)
  return { width: Math.max(1, Math.round(width * shrink)), height: Math.max(1, Math.round(height * shrink)) }
}

// Nothing when it can't be drawn, or when the pane changed meanwhile, which stops the program and draws again.
async function drawingOf($: EngineInterface, { language, source }: Part, room: number): Promise<Drawing | undefined> {
  const program = ['python3', `${$.plugin.root}/draw/draw.py`, language, String(room)]
  const made = await $.process.run(program, { stdin: source }).catch(() => undefined)
  return made?.exitCode === 0 ? (JSON.parse(made.stdout) as Drawing) : undefined
}

function picture($: EngineInterface, e: Site, part: Part, key: string, drawing: Drawing, size: Size) {
  const { Box, Button, Image } = $.ui.resolve(e)
  return (
    <Box flexDirection="column">
      <Image source={{ file: drawing.picture, format: 'png' }} columns={size.width} rows={size.height} alt={part.source} />
      <Box gap={2}>
        <Button key={`${key}-copy`} label="Copy" onPress={press => copy($, part.source, press.surface)} />
        <Button key={`${key}-open`} label="Open in the browser" onPress={() => openPage($, drawing.page)} />
      </Box>
    </Box>
  )
}

async function copy($: EngineInterface, text: string, surface: RenderSurface): Promise<void> {
  const { isCopied } = await $.ui.copy({ text, surface })
  $.ui.toast(isCopied ? 'Copied the source' : 'Could not copy it')
}

async function openPage($: EngineInterface, page: string): Promise<void> {
  const { stdout, stderr } = await $.process.run([`${$.plugin.root}/draw/open.sh`, page])
  const said = (stdout + stderr).trim()
  if (said) $.ui.toast(said)
}

function source($: EngineInterface, e: Site, part: Part) {
  const { Markdown } = $.ui.resolve(e)
  return <Markdown text={`\`\`\`text\n${part.source.trimEnd()}\n\`\`\``} />
}

// Text, not a picture: it can be selected.
function cards($: EngineInterface, e: Site, source: string) {
  const { Box, Text } = $.ui.resolve(e)
  return (
    <Box flexDirection="column" gap={1}>
      {cardsIn(source).map(card => (
        <Box flexDirection="column" backgroundColor="#262739" paddingX={2} width="100%">
          <Text bold color={card.color}>{card.title}</Text>
          <Text>{card.text}</Text>
        </Box>
      ))}
    </Box>
  )
}

function cardsIn(source: string): Card[] {
  return source.trim().split(/\n\s*\n/).map(card => {
    const [head = '', ...text] = card.split('\n')
    const [, role = '', title = head] = head.match(/^(\w+):\s*(.*)$/) ?? []
    return { color: COLORS[role] ?? '#cdd6f4', title, text: text.join(' ') }
  })
}
