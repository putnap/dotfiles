// Claude's reply, with its diagrams drawn (drawing.tsx) and, in Rex, its file paths as links: a click opens the file in
// the tab's Neovim, which rex-to-nvim tells Rex. One add-on does both, as only one can draw a reply.
// Fullscreen Claude gets the plain clicks; cmd-click stays Rex's own, and opens the file's default app.
import type { EngineInterface, Register } from 'claude-code'
import { DRAWN, HOW_TO_DRAW, type Part, canDraw, drawn, partsOf } from './drawing'
import { type Marked, placeAt, withLinks } from './paths'

const MOST_LINKS = 256

export const register: Register = on => {
  on('ui.render', { component: 'AssistantMessage', surface: 'terminal' }, async ($, e, next) => {
    if (e.props.isSummary) return next(e)
    const parts = (await canDraw($)) ? partsOf(e.props.text) : [{ language: '', source: e.props.text }]
    const texts = await linked($, parts)
    if (parts.every(isText) && texts.every(text => text.addresses.length === 0)) return next(e)

    const { Box, Markdown, Text } = $.ui.resolve(e)
    const pieces = parts.map((part, i) => {
      if (!isText(part)) return drawn($, e, part, `drawing-${i}`)
      const { text, addresses } = texts[i]!
      return <Markdown key={`text-${i}`} text={text.trim()} pressableLinks={addresses} onLinkPress={link => open($, link.href)} />
    })
    return (
      <Box marginTop={1}>
        <Text>{e.props.isFirstOfReply ? '⏺ ' : '  '}</Text>
        <Box flexDirection="column" flexGrow={1} gap={1}>{await Promise.all(pieces)}</Box>
      </Box>
    )
  })

  // While the reply is being written, Claude draws it, block by block.
  on('ui.render', { component: 'CodeBlock', surface: 'terminal', props: { language: DRAWN } }, async ($, e, next) => {
    if (!(await canDraw($))) return next(e)
    const { Text } = $.ui.resolve(e)
    return e.props.isClosed ? drawn($, e, e.props, 'drawing') : <Text dimColor>Drawing…</Text>
  })

  on('prompt.compose', async ($, e, next) => {
    const { sections } = await next(e)
    if (!e.surfaces.includes('terminal') || !(await canDraw($))) return { sections }
    return { sections: [...sections, { id: 'answers:drawings', text: HOW_TO_DRAW, scope: 'session' }] }
  })
}

function isText(part: Part): boolean {
  return part.language === ''
}

// The texts with their paths as links; as they were outside Rex, and with more links than Claude lets one reply answer for.
async function linked($: EngineInterface, parts: Part[]): Promise<Marked[]> {
  const plain = parts.map(part => ({ text: part.source, addresses: [] }))
  if (!(await $.env.get('REX_BLOCK'))) return plain
  const marked = await Promise.all(parts.map(part => withLinks(part.source, path => fileAt($, path))))
  const links = marked.flatMap(text => text.addresses)
  return links.length > MOST_LINKS ? plain : marked
}

// A path is written from the folder Claude is in now, or from where it started.
async function fileAt($: EngineInterface, path: string): Promise<string | undefined> {
  const home = await $.env.get('HOME')
  if (path.startsWith('~/')) return isFile($, `${home}${path.slice(1)}`)
  if (path.startsWith('/')) return isFile($, path)
  return (await isFile($, `${await $.session.cwd()}/${path}`)) ?? isFile($, `${await $.session.root()}/${path}`)
}

async function isFile($: EngineInterface, path: string): Promise<string | undefined> {
  const found = await $.fs.stat(path).catch(() => undefined)
  return found?.kind === 'file' ? path : undefined
}

async function open($: EngineInterface, address: string): Promise<void> {
  const { path, line, column } = placeAt(address)
  const home = await $.env.get('HOME')
  const told = await $.process.run([`${home}/.local/bin/rex-to-nvim`, path, String(line), String(column)])
  if (told.exitCode !== 0) $.ui.toast(told.stderr.trim())
}
