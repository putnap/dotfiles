// In Rex, a file path in Claude's reply is a link, and a click opens it in the tab's Neovim: rex-to-nvim tells Rex.
// Fullscreen Claude gets the plain clicks; cmd-click stays Rex's own, and opens the file's default app.
import type { EngineInterface, Register } from 'claude-code'
import { placeAt, withLinks } from './paths'

const MOST_LINKS = 256

export const register: Register = on => {
  on('ui.render', { component: 'AssistantMessage', surface: 'terminal' }, async ($, e, next) => {
    if (e.props.isSummary || !(await $.env.get('REX_BLOCK'))) return next(e)
    const { text, addresses } = await withLinks(e.props.text, path => fileAt($, path))
    // More than Claude lets one reply answer for: drawn as ever.
    if (addresses.length === 0 || addresses.length > MOST_LINKS) return next(e)
    const { Box, Markdown, Text } = $.ui.resolve(e)
    return (
      <Box marginTop={1}>
        <Text>{e.props.isFirstOfReply ? '⏺ ' : '  '}</Text>
        <Box flexGrow={1}>
          <Markdown key="reply" text={text} pressableLinks={addresses} onLinkPress={link => open($, link.href)} />
        </Box>
      </Box>
    )
  })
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
