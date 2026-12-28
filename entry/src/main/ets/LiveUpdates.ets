import { RequestScope } from './ConnectHttp'
import { webSocket } from '@kit.NetworkKit'

export type OpenSocket = (ws: webSocket.WebSocket, active: () => boolean, scope: RequestScope) => Promise<boolean>
export type LiveState = '实时' | '重连中' | '轮询'

export interface Cursor {
  eventLogId?: string
  snapshotSequence: number
}

interface StreamFrame {
  _tag: string
  requestId?: string
}

interface Subscription {
  threadId?: string
  afterSequence: number
  eventLogId?: string
}

export function closeSocket(ws: webSocket.WebSocket): void {
  ws.off('open')
  ws.off('message')
  ws.off('error')
  ws.off('close')
  ws.close().catch(() => {})
}

// A subscription owns one visible route. Resume from the last applied HTTP
// snapshot, never from a chunk whose corresponding refresh may have failed.
export class LiveUpdates {
  private ticket?: RequestScope
  private socket?: webSocket.WebSocket
  private retry: number = -1
  private beat: number = -1
  private timeout: number = -1
  private delay: number = 1000
  private cursor?: Cursor
  private threadId: string = ''
  private connect: OpenSocket
  private changed: () => void
  private retries: number = 0
  private status?: (state: LiveState, retries: number) => void

  constructor(connect: OpenSocket, changed: () => void, status?: (state: LiveState, retries: number) => void) {
    this.connect = connect
    this.changed = changed
    this.status = status
  }

  watch(snapshot: Cursor, threadId: string = ''): void {
    if (!Number.isSafeInteger(snapshot.snapshotSequence) || snapshot.snapshotSequence < 0) {
      this.stop()
      return
    }
    if (this.threadId !== threadId || this.cursor?.eventLogId !== snapshot.eventLogId) {
      this.stop()
    }
    this.threadId = threadId
    this.cursor = { eventLogId: snapshot.eventLogId, snapshotSequence: snapshot.snapshotSequence }
    this.resume()
  }

  resume(): void {
    if (this.cursor && !this.socket && this.retry === -1) {
      this.open()
    }
  }

  stop(): void {
    this.cursor = undefined
    this.pause()
  }

  // Network loss keeps the applied cursor. Leaving the route calls stop()
  // instead so recovery can never reopen a previous thread's subscription.
  pause(): void {
    clearTimeout(this.retry)
    this.retry = -1
    this.delay = 1000
    this.release()
    this.status?.('轮询', this.retries)
  }

  private release(): void {
    clearTimeout(this.timeout)
    clearInterval(this.beat)
    this.ticket?.cancel()
    this.ticket = undefined
    const ws = this.socket
    this.socket = undefined
    if (ws) {
      closeSocket(ws)
    }
  }

  private reconnect(): void {
    this.release()
    // Backoff longer than a foreground poll means HTTP is the next update.
    this.status?.(this.delay >= 8000 ? '轮询' : '重连中', this.retries)
    this.retry = setTimeout(() => {
      this.retry = -1
      this.retries++
      this.status?.('重连中', this.retries)
      this.open()
    }, this.delay)
    this.delay = Math.min(this.delay * 2, 30000)
  }

  private open(): void {
    const cursor = this.cursor
    if (!cursor) {
      return
    }
    try {
      const ws = webSocket.createWebSocket()
      this.socket = ws
      this.ticket = new RequestScope()
      const failed = (): void => {
        if (this.socket === ws) {
          this.reconnect()
        }
      }
      const send = (body: string): void => {
        ws.send(body).then((ok: boolean) => {
          if (!ok) {
            failed()
          }
        }).catch(failed)
      }
      this.timeout = setTimeout(failed, 30000)
      ws.on('open', () => {
        if (this.socket !== ws) {
          return
        }
        clearTimeout(this.timeout)
        const payload: Subscription = {
          threadId: this.threadId || undefined,
          afterSequence: cursor.snapshotSequence,
          eventLogId: cursor.eventLogId
        }
        send(JSON.stringify({
          _tag: 'Request',
          id: '1',
          tag: this.threadId ? 'orchestration.subscribeThread' : 'orchestration.subscribeShell',
          headers: [],
          payload: payload
        }))
        this.status?.('实时', this.retries)
        this.beat = setInterval(() => {
          this.timeout = setTimeout(failed, 10000)
          send('{"_tag":"Ping"}')
        }, 15000)
      })
      ws.on('message', (err, raw) => {
        if (this.socket !== ws) {
          return
        }
        if (err || typeof raw !== 'string') {
          failed()
          return
        }
        try {
          const frame = JSON.parse(raw) as StreamFrame
          if (frame._tag === 'Pong') {
            clearTimeout(this.timeout)
            this.delay = 1000
          } else if (frame._tag === 'Chunk' && frame.requestId === '1') {
            send('{"_tag":"Ack","requestId":"1"}')
            this.changed()
          } else if (frame._tag === 'Exit' || frame._tag === 'Defect') {
            failed()
          }
        } catch {
          failed()
        }
      })
      ws.on('error', failed)
      ws.on('close', failed)
      this.connect(ws, () => this.socket === ws, this.ticket)
        .then((ok: boolean) => {
          if (!ok) {
            failed()
          }
        }).catch(failed)
    } catch {
      this.reconnect()
    }
  }
}
