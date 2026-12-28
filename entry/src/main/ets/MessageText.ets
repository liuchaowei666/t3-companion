import { url } from '@kit.ArkTS'

export interface TextBlock {
  code: boolean
  language: string
  text: string
  divider?: boolean
  table?: string[][]
}

export interface DelegatedCard {
  title: string
  status: string
  failed: boolean
  detail: string
}

export interface TextRun {
  text: string
  heading: number
  bold: boolean
  code: boolean
  italic?: boolean
  strike?: boolean
  quoteBar?: boolean
  link?: LinkTarget
}

export interface LinkTarget {
  kind: 'web' | 'path' | 'thread' | 'image'
  destination: string
}

interface InlineLink {
  label: string
  target: LinkTarget
  end: number
}

export function linkedThreadId(destination: string): string {
  try {
    // A v2 link carries the environment before the thread ID. Only the
    // final component can select a row. Never use a query or fragment.
    const url = /^t3-thread%3a%2f%2f/i.test(destination) ? decodeURIComponent(destination) : destination
    const match = /^t3-thread:\/\/(?:[^/\s\\]+\/)*([a-z0-9_:%-]+)\/?$/i.exec(url.split(/[?#]/)[0])
    const id = match?.[1] ?? ''
    return /^[a-z0-9_:%-]+$/i.test(decodeURIComponent(id)) ? id : ''
  } catch {
    return ''
  }
}

export function pathPreview(destination: string): string {
  let path = destination.split(/[?#]/)[0]
  try {
    path = decodeURIComponent(path).split(/[?#]/)[0]
  } catch {
    return '文件'
  }
  const name = (path.split(/[\\/]/).pop() ?? '').replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, '')
  if (!name || /^[a-z][a-z0-9+.-]*:/i.test(name)) {
    return '文件'
  }
  return name.length > 36 ? name.slice(0, 15) + '…' + name.slice(-18) : name
}

export function canOpenLink(link: LinkTarget): boolean {
  const raw = link.destination
  if (link.kind !== 'web' || !/^https?:\/\/[^/?#\\\s]/i.test(raw) ||
    /[\s\\\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/.test(raw)) {
    return false
  }
  try {
    const parsed = url.URL.parseURL(raw)
    return (parsed.protocol === 'http:' || parsed.protocol === 'https:') && !!parsed.hostname &&
      !parsed.username && !parsed.password
  } catch {
    return false
  }
}

interface ParsedQuoted {
  value: string
  end: number
}

interface ParsedBracket {
  value: string
  end: number
}

interface DelegatedHeader {
  title: string
  status: string
  detail: string
}

interface StatusPresentation {
  label: string
  failed: boolean
}

interface EmphasisFrame {
  kind: string
  marker: string
  runIndex: number
}

// A bare scheme is useful documentation. Require a destination without
// backtracking into the scheme separators or swallowing inline code delimiters.
const THREAD_REFERENCE = /t3-thread(?:%3a|:)(?:%2f%2f|\/\/)?(?!%2f%2f|\/\/)[^`\s)\]}<>'"，。；、]+/gi

function stripThreadReferences(text: string): string {
  return (text ?? '').replace(THREAD_REFERENCE, (_url: string, offset: number): string =>
    text.charAt(offset - 1) === '`' ? 't3-thread://' : '')
}

function parseQuotedValue(line: string, start: number): ParsedQuoted | undefined {
  if (line.charAt(start) !== '"') {
    return undefined
  }
  let value = ''
  let i = start + 1
  while (i < line.length) {
    const ch = line.charAt(i)
    if (ch === '\\' && i + 1 < line.length) {
      const next = line.charAt(i + 1)
      if (next === '"' || next === '\\') {
        value += next
      } else {
        value += ch + next
      }
      i += 2
      continue
    }
    if (ch === '"') {
      return { value: value, end: i }
    }
    value += ch
    i++
  }
  return undefined
}

function parseBracketValue(line: string, start: number): ParsedBracket | undefined {
  let i = start
  while (i < line.length && (line.charAt(i) === ' ' || line.charAt(i) === '\t')) {
    i++
  }
  if (line.charAt(i) !== '[') {
    return undefined
  }
  i++
  let value = ''
  while (i < line.length) {
    const ch = line.charAt(i)
    if (ch === '\\' && i + 1 < line.length) {
      value += line.charAt(i + 1)
      i += 2
      continue
    }
    if (ch === ']') {
      return { value: value, end: i }
    }
    value += ch
    i++
  }
  return undefined
}

// Discard the complete first metadata line (which may include colons, nested
// parentheses and raw/encoded child-thread links) while parsing its header.
function parseDelegatedHeader(raw: string): DelegatedHeader | undefined {
  const lineBreak = raw.indexOf('\n')
  const firstLine = (lineBreak < 0 ? raw : raw.slice(0, lineBreak)).replace(/\r$/, '')
  const prefix = /^Delegated task[ \t]+/.exec(firstLine)
  if (!prefix) {
    return undefined
  }
  const quoted = parseQuotedValue(firstLine, prefix[0].length)
  if (!quoted) {
    return undefined
  }
  const bracket = parseBracketValue(firstLine, quoted.end + 1)
  if (!bracket) {
    return undefined
  }
  const detail = lineBreak < 0 ? '' : raw.slice(lineBreak + 1).trim()
  return {
    title: quoted.value.trim() || '子任务',
    status: bracket.value.trim(),
    detail: detail
  }
}

function completionStatus(value?: Object): string {
  if (!value || typeof value !== 'object') {
    return ''
  }
  const record = value as Record<string, Object>
  const status = record['status']
  return typeof status === 'string' ? status.trim() : ''
}

function presentDelegatedStatus(rawStatus: string): StatusPresentation {
  const normalized = rawStatus.trim().toLowerCase().replace(/[-\s]+/g, '_')
  if (!normalized || normalized === 'completed' || normalized === 'complete' ||
    normalized === 'success' || normalized === 'succeeded' || normalized === 'done') {
    return { label: '子任务已完成', failed: false }
  }
  if (normalized === 'failed' || normalized === 'fail' || normalized === 'failure' ||
    normalized === 'error') {
    return { label: '子任务失败', failed: true }
  }
  if (normalized === 'cancelled' || normalized === 'canceled' || normalized === 'cancel') {
    return { label: '子任务已取消', failed: true }
  }
  if (normalized === 'timeout' || normalized === 'timed_out' || normalized === 'timedout' ||
    normalized === 'time_out') {
    return { label: '子任务超时', failed: true }
  }
  return { label: '子任务 · ' + (rawStatus.trim() || '未知'), failed: false }
}

export function delegatedSummary(text: string, delegatedCompletion?: Object): DelegatedCard | undefined {
  const raw = stripMessageWrappers(text).trim()
  const header = parseDelegatedHeader(raw)
  if (!header && !delegatedCompletion) {
    return undefined
  }
  const completion = completionStatus(delegatedCompletion)
  const rawStatus = completion || (header ? header.status : '') || 'completed'
  const presentation = presentDelegatedStatus(rawStatus)
  const detailSource = header ? header.detail : raw
  const detail = stripThreadReferences(detailSource).trim()
  return {
    title: header ? header.title : '子任务',
    status: presentation.label,
    failed: presentation.failed,
    detail: detail
  }
}

// Remove internal instruction blocks and unwrap <user_request> tags even when
// they appear alongside extra context text.
export function stripMessageWrappers(text: string): string {
  const original = text ?? ''
  let value = original
  value = value.replace(/<t3_code_instructions(?:\s[^>]*)?>[\s\S]*?<\/t3_code_instructions\s*>/gi, '')
  value = value.replace(/<t3_code_instructions(?:\s[^>]*)?>[\s\S]*$/i, '')
  value = value.replace(/<\/?t3_code_instructions(?:\s[^>]*)?>/gi, '')
  value = value.replace(/<user_request(?:\s[^>]*)?>/gi, '')
  value = value.replace(/<\/user_request\s*>/gi, '')
  return value === original ? original : value.trim()
}

function isHorizontalRule(line: string): boolean {
  return /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/.test(line)
}

export const TABLE_PREVIEW_ROWS: number = 10

// Retain empty cells and escaped pipes. Outer pipes are optional in Markdown.
function tableCells(line: string): string[] {
  const raw = line.trim()
  const cells: string[] = []
  let cell = ''
  for (let i = raw.startsWith('|') ? 1 : 0; i < raw.length; i++) {
    if (raw[i] === '\\' && i + 1 < raw.length) {
      const next = raw[++i]
      cell += next === '|' ? next : '\\' + next
    } else if (raw[i] === '|') {
      cells.push(cell.trim())
      cell = ''
    } else {
      cell += raw[i]
    }
  }
  if (cell || !raw.endsWith('|')) {
    cells.push(cell.trim())
  }
  return cells
}

function appendProse(blocks: TextBlock[], lines: string[]): void {
  let start = 0
  const flush = (end: number): void => {
    const text = lines.slice(start, end).join('\n')
    if (text.trim()) {
      blocks.push({ code: false, language: '', text: text })
    }
  }
  for (let i = 0; i + 1 < lines.length; i++) {
    if (!lines[i].includes('|') || !lines[i + 1].includes('|') || !lines[i + 1].includes('-')) {
      continue
    }
    const separator = tableCells(lines[i + 1])
    if (!separator.length || !separator.every((cell: string) => /^:?-+:?$/.test(cell))) {
      continue
    }
    const header = tableCells(lines[i])
    if (header.length !== separator.length || header.length > 64) {
      continue
    }
    flush(i)
    const rows: string[][] = [header]
    let end = i + 2
    while (end < lines.length && lines[end].includes('|')) {
      const row = tableCells(lines[end])
      // Keep malformed, excessively wide lines out of the native cell tree.
      if (row.length > 64) {
        break
      }
      while (row.length < header.length) {
        row.push('')
      }
      rows.push(row)
      end++
    }
    blocks.push({ code: false, language: '', text: lines.slice(i, end).join('\n'), table: rows })
    start = end
    i = end - 1
  }
  flush(lines.length)
}

function findClosingBracket(line: string, start: number): number {
  let depth = 1
  let i = start
  while (i < line.length) {
    const ch = line.charAt(i)
    if (ch === '\\' && i + 1 < line.length) {
      i += 2
      continue
    }
    if (ch === '[') {
      depth++
    } else if (ch === ']') {
      depth--
      if (depth === 0) {
        return i
      }
    }
    i++
  }
  return -1
}

function findClosingParen(line: string, start: number, allowSpaces: boolean = false): number {
  let depth = 1
  let i = start
  while (i < line.length) {
    const ch = line.charAt(i)
    if (ch === '\\' && i + 1 < line.length) {
      i += 2
      continue
    }
    if (!allowSpaces && (ch === ' ' || ch === '\t')) {
      return -1
    }
    if (ch === '(') {
      depth++
    } else if (ch === ')') {
      depth--
      if (depth === 0) {
        return i
      }
    }
    i++
  }
  return -1
}

// Keep links and images readable: show only the label/alt text and hide raw
// file://, t3-thread:// URLs, including destinations with balanced parentheses.
export function stripMarkdownLinks(line: string): string {
  const source = line ?? ''
  let out = ''
  let i = 0
  while (i < source.length) {
    const ch = source.charAt(i)
    const image = ch === '!' && i + 1 < source.length && source.charAt(i + 1) === '['
    if (ch === '[' || image) {
      const labelStart = image ? i + 2 : i + 1
      const labelEnd = findClosingBracket(source, labelStart)
      if (labelEnd >= 0 && source.charAt(labelEnd + 1) === '(') {
        const destEnd = findClosingParen(source, labelEnd + 2)
        if (destEnd >= 0) {
          const label = source.slice(labelStart, labelEnd)
          const rendered = image ? (label.trim() || '图片') : stripMarkdownLinks(label)
          out += rendered
          i = destEnd + 1
          continue
        }
      }
    }
    out += ch
    i++
  }
  return stripThreadReferences(out)
}

// Index labels once so a partial streamed line of unmatched '[' stays linear.
function linkLabels(line: string): Map<number, number> {
  const labels = new Map<number, number>()
  if (!line.includes('](')) {
    return labels
  }
  const stack: number[] = []
  for (let i = 0; i < line.length; i++) {
    if (line.charAt(i) === '\\') {
      i++
    } else if (line.charAt(i) === '[') {
      stack.push(i)
    } else if (line.charAt(i) === ']') {
      const start = stack.pop()
      if (start !== undefined && line.charAt(i + 1) === '(') {
        labels.set(start, i)
      }
    }
  }
  return labels
}

function inlineLink(line: string, start: number, labels: Map<number, number>): InlineLink | undefined {
  const image = line.charAt(start) === '!'
  let label = ''
  let destination = ''
  let end = start
  if (image || line.charAt(start) === '[') {
    const from = start + (image ? 2 : 1)
    const close = labels.get(from - 1)
    if (close === undefined) {
      return undefined
    }
    const stop = findClosingParen(line, close + 2, true)
    if (stop < 0) {
      return undefined
    }
    label = stripMarkdownLinks(line.slice(from, close)).trim()
    destination = line.slice(close + 2, stop).trim().replace(/^<([^<>]+)>$/, '$1')
    end = stop + 1
  } else {
    const raw = /^[^\s\x60<>"'，。；、！？【】]+/.exec(line.slice(start))
    if (!raw) {
      return undefined
    }
    destination = raw[0].replace(/[.,;!?:\]}*]+$/, '')
    let depth = 0
    for (let i = 0; i < destination.length; i++) {
      if (destination.charAt(i) === '(') {
        depth++
      } else if (destination.charAt(i) === ')' && --depth < 0) {
        destination = destination.slice(0, i)
        break
      }
    }
    if (/^(?:https?|file|t3-thread):\/\/$|^t3-thread%3a%2f%2f$/i.test(destination)) {
      return undefined
    }
    end = start + destination.length
  }
  if (!destination) {
    return undefined
  }
  const target: LinkTarget = { kind: 'path', destination: destination }
  if (image) {
    target.kind = 'image'
  } else if (/^t3-thread(?:%3a|:)/i.test(destination)) {
    target.kind = 'thread'
  } else if (/^https?:\/\//i.test(destination)) {
    target.kind = 'web'
    if (!canOpenLink(target)) {
      target.kind = 'path'
    }
  }
  if (target.kind !== 'web' && /(?:[a-z]:[\\/]|file:\/\/|^\/|^\\\\)/i.test(label)) {
    label = pathPreview(label)
  }
  if (!label) {
    label = target.kind === 'image' ? '图片' : (target.kind === 'thread' ? '会话' :
      (target.kind === 'web' ? destination : pathPreview(destination)))
  }
  return { label: label, target: target, end: end }
}

function formatProse(value: string): string {
  return value.replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/?details(?:\s[^>]*)?>/gi, '\n')
    .replace(/<summary(?:\s[^>]*)?>/gi, '\n### ')
    .replace(/<\/summary\s*>/gi, '\n')
}

// Only normalize prose. Inline examples and fenced source must stay literal.
function proseLines(line: string): string[] {
  const closers = codeClosers(line)
  const ticks = /`+/g
  let start = 0
  let result = ''
  let match = ticks.exec(line)
  while (match) {
    const end = closers.get(match.index)
    if (end !== undefined) {
      result += formatProse(line.slice(start, match.index))
      start = end + match[0].length
      result += line.slice(match.index, start)
      ticks.lastIndex = start
    }
    match = ticks.exec(line)
  }
  result += formatProse(line.slice(start))
  if (/<\/?(?:details|summary)\b/i.test(line)) {
    const formatted = result.replace(/^\n+|\n+$/g, '').replace(/\n{2,}/g, '\n')
    return formatted.trim() ? formatted.split('\n') : []
  }
  return result.split('\n')
}

// Keep indentation and show in-progress fences while a reply is streaming.
export function splitBlocks(text: string): TextBlock[] {
  const cleaned = stripMessageWrappers(text)
  const blocks: TextBlock[] = []
  let lines: string[] = []
  let fence = 0
  let language = ''
  const flush = (): void => {
    if (!fence) {
      appendProse(blocks, lines)
    } else {
      const body = lines.join('\n')
      if (body.trim()) {
        blocks.push({ code: true, language: language, text: body })
      }
    }
    lines = []
  }
  const appendLine = (line: string): void => {
    const match = /^ {0,3}(`{3,})([^`]*)$/.exec(line)
    if (match && !fence) {
      flush()
      fence = match[1].length
      language = match[2].trim()
    } else if (match && match[1].length >= fence && !match[2].trim()) {
      flush()
      fence = 0
      language = ''
    } else if (fence) {
      lines.push(line)
    } else if (isHorizontalRule(line)) {
      flush()
      blocks.push({ code: false, language: '', text: '', divider: true })
    } else {
      lines.push(line)
    }
  }
  for (const line of cleaned.split(/\r?\n/)) {
    if (fence || !line.includes('<')) {
      appendLine(line)
    } else {
      for (const part of proseLines(line)) {
        appendLine(part)
      }
    }
  }
  flush()
  return blocks
}

// Index the next equal-length delimiter once. An unmatched run must not
// consume part of a longer run, or repeatedly scan the rest of the line.
function codeClosers(line: string): Map<number, number> {
  const previous = new Map<number, number>()
  const closers = new Map<number, number>()
  const ticks = /`+/g
  let match = ticks.exec(line)
  while (match) {
    const size = match[0].length
    const before = previous.get(size)
    if (before !== undefined) {
      closers.set(before, match.index)
    }
    previous.set(size, match.index)
    match = ticks.exec(line)
  }
  return closers
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r'
}

function isAlphaNumeric(ch: string): boolean {
  if (!ch) {
    return false
  }
  const code = ch.charCodeAt(0)
  return (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122)
}

function listIndent(raw: string): string {
  let width = 0
  for (let i = 0; i < raw.length; i++) {
    width += raw.charAt(i) === '\t' ? 2 : 1
  }
  return ' '.repeat(Math.min(width, 12))
}

function makeRun(text: string, heading: number, bold: boolean, code: boolean,
  italic: boolean, strike: boolean): TextRun {
  const run: TextRun = { text: text, heading: heading, bold: bold, code: code }
  if (italic) {
    run.italic = true
  }
  if (strike) {
    run.strike = true
  }
  return run
}

function findCloseMarker(text: string, from: number, marker: string, kind: string): number {
  const char = marker.charAt(0)
  let i = from
  while (i < text.length) {
    if (text.charAt(i) === char) {
      let run = 1
      while (i + run < text.length && text.charAt(i + run) === char) {
        run++
      }
      if (marker.length === 1) {
        if (run === 1) {
          const prev = i > 0 ? text.charAt(i - 1) : ''
          const next = i + 1 < text.length ? text.charAt(i + 1) : ''
          if (!isWhitespaceChar(prev)) {
            if (kind === 'underscore') {
              if (!isAlphaNumeric(next)) {
                return i
              }
            } else {
              return i
            }
          }
        }
      } else if (run === marker.length) {
        const prev = i > 0 ? text.charAt(i - 1) : ''
        if (!isWhitespaceChar(prev)) {
          return i
        }
      }
      i += run
      continue
    }
    i++
  }
  return -1
}

function removeFrame(frames: EmphasisFrame[], kind: string): void {
  for (let i = frames.length - 1; i >= 0; i--) {
    if (frames[i].kind === kind) {
      frames.splice(i, 1)
      return
    }
  }
}

// Keep each prose block selectable as one Text. Merge adjacent styles, including
// plain lines and list items, so large replies don't create a node per line.
export function textRuns(text: string): TextRun[] {
  const runs: TextRun[] = []
  let heading = 0
  let bold = false
  let italic = false
  let strike = false
  const frames: EmphasisFrame[] = []
  const append = (value: string, code: boolean = false): void => {
    if (!value) {
      return
    }
    const last = runs[runs.length - 1]
    if (last && !last.link && !last.quoteBar && last.heading === heading && last.bold === bold && last.code === code &&
      (last.italic === true) === italic && (last.strike === true) === strike) {
      last.text += value
    } else {
      runs.push(makeRun(value, heading, bold, code, italic, strike))
    }
  }
  const openFrame = (kind: string, marker: string): void => {
    frames.push({ kind: kind, marker: marker, runIndex: runs.length })
  }
  const lines = text.split('\n')
  let lineStart = 0
  for (let lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    const line = lines[lineIndex]
    let p = 0
    const quote = /^ {0,3}(?:>[ \t]+)+/.exec(line)
    if (quote) {
      p = quote[0].length
      runs.push({ text: '  ▎ ', heading: 0, bold: false, code: false, quoteBar: true })
    }
    const content = line.slice(p)
    const headingMatch = /^( {0,3})(#{1,6})[ \t]+/.exec(content)
    if (headingMatch) {
      heading = headingMatch[2].length
      p += headingMatch[0].length
    } else {
      heading = 0
      const bullet = /^([ \t]*)[-*+][ \t]+/.exec(content)
      if (bullet) {
        append(listIndent(bullet[1]) + '•  ')
        p += bullet[0].length
      } else {
        const ordered = /^([ \t]*)(\d{1,9})[.)][ \t]+/.exec(content)
        if (ordered) {
          append(listIndent(ordered[1]) + ordered[2] + '. ')
          p += ordered[0].length
        }
      }
    }
    const closers = line.includes('`') ? codeClosers(line) : undefined
    const markers = /!?\[|(?:https?|file|t3-thread):\/\/|t3-thread%3a%2f%2f|[a-z]:\\/gi
    const labels = linkLabels(line)
    let marker = markers.exec(line)
    while (p < line.length) {
      if (marker && marker.index < p) {
        markers.lastIndex = p
        marker = markers.exec(line)
      }
      if (marker && marker.index === p) {
        const link = inlineLink(line, p, labels)
        if (link) {
          const span = makeRun(link.label, heading, bold, false, italic, strike)
          span.link = link.target
          runs.push(span)
          p = link.end
          continue
        }
        marker = markers.exec(line)
      }
      const ch = line.charAt(p)
      if (ch === '`') {
        let run = 1
        while (p + run < line.length && line.charAt(p + run) === '`') {
          run++
        }
        const end = closers?.get(p)
        if (end !== undefined) {
          append(line.slice(p + run, end), true)
          p = end + run
        } else {
          append(line.slice(p, p + run))
          p += run
        }
        continue
      }
      if (ch === '*' || ch === '_' || ch === '~') {
        let run = 1
        while (p + run < line.length && line.charAt(p + run) === ch) {
          run++
        }
        const absolute = lineStart + p
        if (ch === '~') {
          if (run === 2) {
            if (strike) {
              const prev = absolute > 0 ? text.charAt(absolute - 1) : ''
              if (!isWhitespaceChar(prev)) {
                strike = false
                removeFrame(frames, 'strike')
              } else {
                append('~~')
              }
            } else {
              const next = p + 2 < line.length ? line.charAt(p + 2) : ''
              if (next && !isWhitespaceChar(next) &&
                findCloseMarker(text, absolute + 2, '~~', 'strike') >= 0) {
                openFrame('strike', '~~')
                strike = true
              } else {
                append('~~')
              }
            }
          } else {
            append(line.slice(p, p + run))
          }
          p += run
          continue
        }
        if (ch === '_') {
          if (run === 1) {
            if (italic) {
              const prev = absolute > 0 ? text.charAt(absolute - 1) : ''
              const next = absolute + 1 < text.length ? text.charAt(absolute + 1) : ''
              if (!isWhitespaceChar(prev) && !isAlphaNumeric(next)) {
                italic = false
                removeFrame(frames, 'italic')
              } else {
                append('_')
              }
            } else {
              const prev = absolute > 0 ? text.charAt(absolute - 1) : ''
              const next = p + 1 < line.length ? line.charAt(p + 1) : ''
              if (next && !isWhitespaceChar(next) && !isAlphaNumeric(prev) &&
                findCloseMarker(text, absolute + 1, '_', 'underscore') >= 0) {
                openFrame('italic', '_')
                italic = true
              } else {
                append('_')
              }
            }
          } else {
            append(line.slice(p, p + run))
          }
          p += run
          continue
        }
        if (run === 2) {
          if (bold) {
            const prev = absolute > 0 ? text.charAt(absolute - 1) : ''
            if (!isWhitespaceChar(prev)) {
              bold = false
              removeFrame(frames, 'bold')
            } else {
              append('**')
            }
          } else {
            const next = p + 2 < line.length ? line.charAt(p + 2) : ''
            if (next && !isWhitespaceChar(next) &&
              findCloseMarker(text, absolute + 2, '**', 'bold') >= 0) {
              openFrame('bold', '**')
              bold = true
            } else {
              append('**')
            }
          }
        } else if (run === 1) {
          if (italic) {
            const prev = absolute > 0 ? text.charAt(absolute - 1) : ''
            if (!isWhitespaceChar(prev)) {
              italic = false
              removeFrame(frames, 'italic')
            } else {
              append('*')
            }
          } else {
            const next = p + 1 < line.length ? line.charAt(p + 1) : ''
            if (next && !isWhitespaceChar(next) &&
              findCloseMarker(text, absolute + 1, '*', 'asterisk') >= 0) {
              openFrame('italic', '*')
              italic = true
            } else {
              append('*')
            }
          }
        } else {
          append(line.slice(p, p + run))
        }
        p += run
        continue
      }
      let next = p + 1
      while (next < line.length && (!marker || next < marker.index)) {
        const candidate = line.charAt(next)
        if (candidate === '`' || candidate === '*' || candidate === '_' || candidate === '~') {
          break
        }
        next++
      }
      append(line.slice(p, next))
      p = next
    }
    if (lineIndex < lines.length - 1) {
      append('\n')
    }
    lineStart += line.length + 1
  }
  // Streaming markers that never found a valid closer stay literal.
  for (let f = frames.length - 1; f >= 0; f--) {
    const frame = frames[f]
    for (let j = frame.runIndex; j < runs.length; j++) {
      const run = runs[j]
      if (frame.kind === 'bold') {
        run.bold = false
      } else if (frame.kind === 'italic') {
        run.italic = false
      } else {
        run.strike = false
      }
    }
    runs.splice(frame.runIndex, 0, makeRun(frame.marker, 0, false, false, false, false))
  }
  return runs
}

// Each visible MarkdownView owns one cache. Exact string keys avoid hash
// collisions and a streamed edit evicts the previous body and its cell runs.
export class MessageRenderCache {
  private source?: string
  private status?: string
  private card?: DelegatedCard
  private bodyKey?: string
  private expanded: boolean = false
  private parts: TextBlock[] = []
  private inline: Map<string, TextRun[]> = new Map()

  summary(text: string, completion?: Object): DelegatedCard | undefined {
    const status = completion ? completionStatus(completion) : undefined
    if (this.source !== text || this.status !== status) {
      this.source = text
      this.status = status
      this.card = delegatedSummary(text, completion)
    }
    return this.card
  }

  blocks(contentKey: string, expanded: boolean): TextBlock[] {
    if (this.bodyKey !== contentKey || this.expanded !== expanded) {
      this.bodyKey = contentKey
      this.expanded = expanded
      this.parts = splitBlocks(contentKey)
      this.inline.clear()
    }
    return this.parts
  }

  runs(text: string): TextRun[] {
    let parsed = this.inline.get(text)
    if (!parsed) {
      parsed = textRuns(text)
      this.inline.set(text, parsed)
    }
    return parsed
  }
}

export function messageTime(iso: string): string {
  const time = new Date(iso)
  if (!Number.isFinite(time.getTime())) {
    return ''
  }
  return String(time.getHours()).padStart(2, '0') + ':' + String(time.getMinutes()).padStart(2, '0')
}
