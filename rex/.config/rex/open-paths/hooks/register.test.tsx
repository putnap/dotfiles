import { expect, test } from 'claude-code/testing'

const HOME = '/home/me'
const FILES = [`${HOME}/app/src/app.rs`, `${HOME}/app/src/it's | (a) "b".md`, `${HOME}/notes.txt`, `${HOME}/app/deep/in.ts`, `${HOME}/app/logo.png`]

// What a reply is drawn as, and what clicks on its links run.
async function reply($: any, on: any, text: string, block: string | undefined = 'block:1') {
  const ran: string[][] = []
  on('env.get', (_: any, e: any) => ({ value: ({ HOME, REX_BLOCK: block } as any)[e.name] }))
  on('session.cwd', () => ({ value: `${HOME}/app/deep` }))
  on('session.root', () => ({ value: `${HOME}/app` }))
  on('fs.stat', (_: any, e: any) => {
    if (!FILES.includes(e.path)) throw new Error('ENOENT')
    return { value: { kind: 'file', size: 1, mtimeMs: 0, isLink: false } }
  })
  on('process.run', (_: any, e: any) => {
    ran.push([...e.argv])
    return { value: { exitCode: 0, stdout: '', stderr: '' } }
  })
  const ui = await $.ui.mount({ plugin: 'open-paths', surface: 'terminal', component: 'AssistantMessage', props: { text, isFirstOfReply: true } })
  const drawn = await ui.find({ type: 'Markdown', key: 'reply' })
  return { ui, ran, text: drawn?.props.text as string | undefined, links: drawn?.props.pressableLinks as string[] | undefined }
}

const APP = `file://${HOME}/app/src/app.rs`

test('paths become links, with their line and column', async ($, on) => {
  const { ui, text } = await reply($, on, 'See src/app.rs:42:7, `src/app.rs:3-9` and [the app](src/app.rs#L5). In in.ts, ~/notes.txt.')
  expect(text).toBe(
    `See [src/app.rs:42:7](${APP}#L42C7), [\`src/app.rs:3-9\`](${APP}#L3C1) and [the app](${APP}#L5C1). ` +
      `In [in.ts](file://${HOME}/app/deep/in.ts), [~/notes.txt](file://${HOME}/notes.txt).`,
  )
  await ui.unmount()
})

test('a click hands rex-to-nvim the path as one plain argument', async ($, on) => {
  const { ui, ran, links } = await reply($, on, 'See `src/it\'s | (a) "b".md:4`.')
  await ui.press({ key: 'reply', link: { href: links![0]! } })
  expect(ran).toEqual([[`${HOME}/.local/bin/rex-to-nvim`, FILES[1]!, '4', '1']])
  await ui.unmount()
})

test('web addresses, code blocks, pictures and what is no file stay as they are', async ($, on) => {
  const kept = 'https://example.com/src/app.rs, src/gone.rs, src/, and/or, logo.png\n```sh\ncat src/app.rs\n```\n'
  const { ui, text, links } = await reply($, on, `${kept}src/app.rs`)
  expect(text).toBe(`${kept}[src/app.rs](${APP})`)
  expect(links).toEqual([APP])
  await ui.unmount()
})

test('a reply without paths, or outside Rex, is drawn by Claude', async ($, on) => {
  const { ui, text } = await reply($, on, 'src/app.rs', '')
  expect(text).toBeUndefined()
  await ui.unmount()
})
