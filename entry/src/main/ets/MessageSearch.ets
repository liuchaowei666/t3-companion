import type { Message } from './T3'

export interface MessageHit {
  id: string
  index: number
}

export interface MessageSelection {
  id: string
  position: number
  count: number
}

// One result per message, newest first. Indices refer to the full snapshot.
export function findMessageHits(messages: Message[], query: string): MessageHit[] {
  const needle = query.trim().toLowerCase()
  const hits: MessageHit[] = []
  if (needle) {
    for (let i = messages.length - 1; i >= 0; i--) {
      if ((messages[i].text ?? '').toLowerCase().includes(needle)) {
        hits.push({ id: messages[i].id, index: i })
      }
    }
  }
  return hits
}

// Position is one-based in the UI. Zero denotes no selection.
export function selectMessageHit(hits: MessageHit[], index: number): MessageSelection {
  const count = hits.length
  if (!count) {
    return { id: '', position: 0, count: 0 }
  }
  const wrapped = ((index % count) + count) % count
  return { id: hits[wrapped].id, position: wrapped + 1, count: count }
}
