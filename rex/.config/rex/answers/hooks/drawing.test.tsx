import { expect, test } from 'claude-code/testing'

const HOME = '/home/me'
const FLOW = 'flowchart LR\n  A --> B\n'
const DRAWING = { page: '/cache/1.html', picture: '/cache/1.png', width: 400, height: 170 }
const READY = `${HOME}/.local/share/claude-answers/ready`
const REX = { HOME, REX_BLOCK: 'block:1' }

// What a reply is drawn as in a terminal with this environment, and what it runs.
async function reply($: any, on: any, text: string, env: Record<string, string> = REX, exitCode = 0, files = [READY, `${HOME}/app/a.rs`]) {
  const ran: any[] = []
  on('env.get', (_: any, e: any) => ({ value: env[e.name] }))
  on('session.cwd', () => ({ value: `${HOME}/app` }))
  on('session.root', () => ({ value: `${HOME}/app` }))
  on('fs.stat', (_: any, e: any) => {
    if (!files.includes(e.path)) throw new Error('ENOENT')
    return { value: { kind: 'file', size: 1, mtimeMs: 0, isLink: false } }
  })
  on('process.run', (_: any, e: any) => {
    ran.push(e)
    return { value: { exitCode, stdout: exitCode === 0 ? JSON.stringify(DRAWING) : '', stderr: '' } }
  })
  const ui = await $.ui.mount({ plugin: 'answers', surface: 'terminal', component: 'AssistantMessage', props: { text, isFirstOfReply: true } })
  return { ui, ran }
}

function fenced(language: string, source: string, marks = '```') {
  return `${marks}${language}\n${source}${marks}\n`
}

test('a diagram is a picture between its texts, whose paths stay links', async ($, on) => {
  const { ui, ran } = await reply($, on, `Before a.rs.\n\n${fenced('mermaid', FLOW)}\nAfter.`)
  const image = await ui.find({ type: 'Image' })
  expect(image?.props.source).toEqual({ file: DRAWING.picture, format: 'png' })
  expect((await ui.find({ key: 'text-0' }))?.props.text).toBe(`Before [a.rs](file://${HOME}/app/a.rs).`)
  expect((await ui.find({ key: 'text-2' }))?.props.text).toBe('After.')
  expect(ran[0].argv.slice(1, 3).map((word: string) => word.split('/').pop())).toEqual(['draw.py', 'mermaid'])
  expect(ran[0].init.stdin).toBe(FLOW)
  await ui.unmount()
})

test('its page opens in the browser', async ($, on) => {
  const { ui, ran } = await reply($, on, fenced('mermaid', FLOW))
  await ui.press({ key: 'drawing-0-open' })
  expect(ran.at(-1).argv[0].endsWith('/draw/open.sh')).toBe(true)
  expect(ran.at(-1).argv[1]).toBe(DRAWING.page)
  await ui.unmount()
})

test('what cannot be drawn is shown as it was written', async ($, on) => {
  const { ui } = await reply($, on, fenced('mermaid', FLOW), REX, 1)
  expect(await ui.find({ type: 'Image' })).toBeUndefined()
  expect((await ui.find({ type: 'Markdown' }))?.props.text).toContain(FLOW)
  await ui.unmount()
})

test('cards are text', async ($, on) => {
  const { ui, ran } = await reply($, on, fenced('cards', 'engine: Worker\nTakes jobs.\n\nPlain\nNo role.\n'))
  expect((await ui.find({ type: 'Text', text: 'Worker' }))?.props.color).toBe('#89b4fa')
  expect(await ui.find({ type: 'Text', text: 'Takes jobs.' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'Plain' })).toBeDefined()
  expect(ran).toEqual([])
  await ui.unmount()
})

test('other code, and a diagram quoted in a longer fence, are drawn by Claude', async ($, on) => {
  const { ui, ran } = await reply($, on, fenced('sh', 'ls\n') + fenced('markdown', fenced('mermaid', FLOW), '````'))
  expect(await ui.find({ key: 'text-0' })).toBeUndefined()
  expect(ran).toEqual([])
  await ui.unmount()
})

for (const [where, env] of [
  ['a terminal without pictures', { HOME, TERM: 'xterm-256color' }],
  ['Neovim in Rex', { ...REX, NVIM: '/tmp/nvim.sock' }],
  ['tmux in Rex', { ...REX, TMUX: '/tmp/tmux' }],
] as const) {
  test(`${where} shows the source`, async ($, on) => {
    const { ui, ran } = await reply($, on, fenced('mermaid', FLOW), env)
    expect(await ui.find({ type: 'Image' })).toBeUndefined()
    expect(ran).toEqual([])
    await ui.unmount()
  })
}

test('a machine that cannot draw shows the source', async ($, on) => {
  const { ui, ran } = await reply($, on, fenced('mermaid', FLOW), REX, 0, [])
  expect(await ui.find({ type: 'Image' })).toBeUndefined()
  expect(ran).toEqual([])
  await ui.unmount()
})

test('Herdr shows the picture', async ($, on) => {
  const { ui } = await reply($, on, fenced('mermaid', FLOW), { HOME, HC_TERMINAL_ID: '1' })
  expect(await ui.find({ type: 'Image' })).toBeDefined()
  await ui.unmount()
})
