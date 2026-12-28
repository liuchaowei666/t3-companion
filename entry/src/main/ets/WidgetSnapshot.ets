import type { Thread } from './T3'

export type WidgetStatus = 'pending' | 'running' | 'failed' | 'idle' | 'offline'

export interface WidgetRow {
  threadId: string
  title: string
  status: WidgetStatus
  updatedAt: string
}

export interface WidgetSnapshot {
  pendingCount: number
  runningCount: number
  failedCount: number
  totalCount: number
  updatedAt: string
  connected: boolean
  topTitle: string
  topStatus: WidgetStatus
  topThreadId: string
  items: WidgetRow[]
}

function clockLabel(date: Date): string {
  if (!Number.isFinite(date.getTime())) return ''
  return String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0')
}

// Reject the entire field before truncation. Never fall back to a message preview.
function displayTitle(value: string): string {
  const title = (value || '').trim()
  if (!title || /[^a-zA-Z0-9\u3400-\u9fff ()（）,，。！!?？、·-]/.test(title) ||
    /token|cookie|bearer|secret|passw|api ?key|authorization|jwt|密码|密钥|令牌|凭据|[a-z0-9-]{20,}|\d{7}/i.test(title)) {
    return '会话'
  }
  return title.length > 48 ? title.slice(0, 47) + '…' : title
}

function compactRow(t: Thread, status: WidgetStatus): WidgetRow {
  const valid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(t.id)
  return { threadId: valid ? t.id : '', title: displayTitle(t.title), status: status,
    updatedAt: clockLabel(new Date(t.updatedAt)) }
}

export function buildWidgetSnapshot(threads: Thread[], connected: boolean, now: Date = new Date()): WidgetSnapshot {
  const result: WidgetSnapshot = {
    pendingCount: 0, runningCount: 0, failedCount: 0, totalCount: connected ? threads.length : 0,
    updatedAt: connected ? clockLabel(now) : '', connected: connected,
    topTitle: '', topStatus: connected ? 'idle' : 'offline', topThreadId: '', items: []
  }
  if (!connected) return result
  const pending: Thread[] = []
  const running: Thread[] = []
  const failed: Thread[] = []
  for (const t of threads) {
    const active = !!t.activeRunId || t.status === 'running'
    if (active) result.runningCount++
    if (t.pendingRuntimeRequest) {
      result.pendingCount++
      if (pending.length < 3) pending.push(t)
    } else if (active) {
      if (running.length < 3) running.push(t)
    } else if (t.status === 'failed') {
      result.failedCount++
      if (failed.length < 3) failed.push(t)
    }
  }
  for (const t of pending.concat(running, failed).slice(0, 3)) {
    result.items.push(compactRow(t, t.pendingRuntimeRequest ? 'pending' :
      (t.activeRunId || t.status === 'running' ? 'running' : 'failed')))
  }
  if (result.items.length) {
    result.topTitle = result.items[0].title
    result.topStatus = result.items[0].status
    result.topThreadId = result.items[0].threadId
  }
  return result
}
