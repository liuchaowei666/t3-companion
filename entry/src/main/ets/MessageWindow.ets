import type { Attachment, Message } from './T3'
import { findMessageHits } from './MessageSearch'
import type { MessageHit } from './MessageSearch'

const PAGE_SIZE: number = 80

@Observed
export class MessageRow {
  id: string
  text: string
  role: string
  createdAt: string
  delegatedCompletion?: Object
  attachments: Attachment[]
  key: string
  dayLabel: string

  constructor(message: Message, dayLabel: string, key: string) {
    this.id = message.id
    this.text = message.text ?? ''
    this.attachments = message.attachments ?? []
    this.role = message.role
    this.createdAt = message.createdAt
    this.delegatedCompletion = message.delegatedCompletion
    this.key = key
    this.dayLabel = dayLabel
  }
}

function dayLabel(date: Date, today: Date, yesterday: Date): string {
  if (date.toDateString() === today.toDateString()) {
    return '今天'
  }
  if (date.toDateString() === yesterday.toDateString()) {
    return '昨天'
  }
  const prefix = date.getFullYear() === today.getFullYear() ? '' : date.getFullYear() + '-'
  return prefix + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0')
}

// Keep the HTTP snapshot outside ArkUI state. Only visible history needs
// observed rows, and streaming edits mutate the existing row in place so
// MarkdownView keeps local expansion state while its text updates.
export class MessageWindow {
  private history: Message[] = []
  private first: number = 0
  private rows: MessageRow[] = []

  hasEarlier(): boolean {
    return this.first > 0
  }

  update(history: Message[], followEnd: boolean): MessageRow[] {
    const anchor = this.rows[0]?.id
    const latest = Math.max(0, history.length - PAGE_SIZE)
    if (followEnd || !anchor) {
      this.first = latest
    } else if (history[this.first]?.id !== anchor) {
      const index = history.findIndex((m: Message) => m.id === anchor)
      this.first = index < 0 ? latest : Math.min(index, latest)
    } else {
      this.first = Math.min(this.first, latest)
    }
    this.history = history
    return this.render()
  }

  earlier(): MessageRow[] {
    if (!this.hasEarlier()) {
      return this.rows
    }
    this.first = Math.max(0, this.first - PAGE_SIZE)
    return this.render()
  }

  search(query: string): MessageHit[] {
    return findMessageHits(this.history, query)
  }

  reveal(hit: MessageHit): MessageRow[] {
    if (hit.index < this.first) {
      const pages = Math.ceil((this.first - hit.index) / PAGE_SIZE)
      this.first = Math.max(0, this.first - pages * PAGE_SIZE)
      return this.render()
    }
    return this.rows
  }

  listIndex(hit: MessageHit): number {
    // The load-earlier control occupies one ListItem when older rows remain.
    return hit.index - this.first + (this.hasEarlier() ? 1 : 0)
  }

  private render(): MessageRow[] {
    const previous = new Map<string, MessageRow>()
    for (const row of this.rows) {
      previous.set(row.id, row)
    }
    const rows: MessageRow[] = []
    const today = new Date()
    const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)
    let lastDay = ''
    for (let i = this.first; i < this.history.length; i++) {
      const m = this.history[i]
      const date = new Date(m.createdAt)
      let label = ''
      if (Number.isFinite(date.getTime()) && date.toDateString() !== lastDay) {
        lastDay = date.toDateString()
        label = dayLabel(date, today, yesterday)
      }
      const key = m.id + '|' + label
      const old = previous.get(m.id)
      if (old && old.key === key) {
        if (old.text !== (m.text ?? '')) {
          old.text = m.text ?? ''
        }
        if (JSON.stringify(old.attachments) !== JSON.stringify(m.attachments ?? [])) {
          old.attachments = m.attachments ?? []
        }
        if (old.role !== m.role) {
          old.role = m.role
        }
        if (old.createdAt !== m.createdAt) {
          old.createdAt = m.createdAt
        }
        if (JSON.stringify(old.delegatedCompletion) !== JSON.stringify(m.delegatedCompletion)) {
          old.delegatedCompletion = m.delegatedCompletion
        }
        rows.push(old)
      } else {
        rows.push(new MessageRow(m, label, key))
      }
    }
    this.rows = rows
    return rows
  }
}
