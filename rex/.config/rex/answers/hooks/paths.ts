// A path as it is written, with the line and column after it: src/app.rs:42:7, src/app.rs:42-50, src/app.rs#L42.
const POSITION = /(?::(\d+)(?::(\d+)|-\d+)?|#L(\d+)(?:-L?\d+)?)$/

// What a reply is made of, the first that fits: a fenced block, a markdown link, code, a web address, a word that may be a path.
const PIECES =
  /(?<fence>^[ \t]*(?<marks>`{3,}|~{3,})[^\n]*\n[\s\S]*?(?:^[ \t]*\k<marks>[`~]*[ \t]*$|$(?![\s\S])))|\[(?<label>[^\]\n]*)\]\((?<target>[^)\s]+)\)|(?<code>`[^`\n]+`)|(?<web>\b[a-z][a-z+.-]*:\/\/[^\s)>\]]+)|(?<word>[~\p{L}\p{N}_@.+/-]*[\p{L}\p{N}_/](?::\d+(?:[:-]\d+)?|#L\d+(?:-L?\d+)?)?)/gmu

// Neovim can't show these; Claude's own link to them opens the usual app.
const NOT_TEXT = /\.(png|jpe?g|gif|webp|pdf|ico|zip|gz)$/i

export type Place = { path: string; line: number; column: number }
export type FindFile = (path: string) => Promise<string | undefined>
export type Marked = { text: string; addresses: string[] }
type Link = { label: string; address: string }

// The reply with each path that is a file here made a link, and where those lead.
export async function withLinks(text: string, findFile: FindFile): Promise<Marked> {
  const pieces = [...text.matchAll(PIECES)]
  const links = await Promise.all(pieces.map(piece => linkFor(piece, findFile)))
  const marked: Marked = { text: '', addresses: [] }
  let at = 0
  for (const [i, piece] of pieces.entries()) {
    const link = links[i]
    if (!link) continue
    marked.text += `${text.slice(at, piece.index)}[${link.label}](${link.address})`
    marked.addresses.push(link.address)
    at = piece.index + piece[0].length
  }
  marked.text += text.slice(at)
  return marked
}

async function linkFor(piece: RegExpMatchArray, findFile: FindFile): Promise<Link | undefined> {
  const { label, target, code, word } = piece.groups!
  const written = target ?? code?.slice(1, -1) ?? word
  if (written === undefined || !looksLikePath(written)) return undefined
  const { path, line, column } = placeIn(written)
  const file = NOT_TEXT.test(path) ? undefined : await findFile(path)
  return file ? { label: label ?? code ?? written, address: addressOf({ path: file, line, column }) } : undefined
}

function looksLikePath(written: string): boolean {
  return /\/|\.\w+/.test(written) && !written.includes('://')
}

function placeIn(written: string): Place {
  const position = written.match(POSITION)
  return {
    path: position ? written.slice(0, position.index) : written,
    line: Number(position?.[1] ?? position?.[3] ?? 0),
    column: Number(position?.[2] ?? 1),
  }
}

function addressOf({ path, line, column }: Place): string {
  const address = path.split('/').map(part => encodeURIComponent(part).replace(/[()]/g, escapeParenthesis)).join('/')
  return `file://${address}${line > 0 ? `#L${line}C${column}` : ''}`
}

function escapeParenthesis(character: string): string {
  return character === '(' ? '%28' : '%29'
}

// The other way round, from the address of a link that was clicked.
export function placeAt(address: string): Place {
  const [, path, line, column] = address.match(/^file:\/\/([^#]*)(?:#L(\d+)C(\d+))?$/) ?? []
  return { path: decodeURIComponent(path ?? ''), line: Number(line ?? 0), column: Number(column ?? 1) }
}
