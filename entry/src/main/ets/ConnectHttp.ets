import { rcp } from '@kit.RemoteCommunicationKit'
import { http } from '@kit.NetworkKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { normalizeHtu } from './Dpop'

export function secureOrigin(value: string): string {
  const raw = value.trim().replace(/\/$/, '')
  const target = normalizeHtu(raw)
  if (!/^https:\/\/[a-zA-Z0-9.-]+(:[0-9]{1,5})?$/.test(raw) || !target) {
    throw new Error('请输入有效的 HTTPS 源地址')
  }
  return target.replace(/\/$/, '')
}

// Only direct-host input accepts pasted deep links. Other origins stay strict.
export function directHostOrigin(value: string): string {
  const match = /^https:\/\/([^/?#]+)/.exec(value.trim())
  return secureOrigin(match ? 'https://' + match[1] : '')
}

export function directHostHint(value: string): string {
  if (!value.trim()) {
    return ''
  }
  try {
    return '将连接至 ' + directHostOrigin(value)
  } catch {
    return '请输入以 https:// 开头的有效主机地址'
  }
}

export interface ConnectResult {
  status: number
  raw: string
  headers: Record<string, string[]>
}

function headerValues(value: Object | undefined): string[] {
  if (typeof value === 'string') {
    return value.trim() ? [value] : []
  }
  if (Array.isArray(value)) {
    const out: string[] = []
    const list = value as Object[]
    for (const item of list) {
      if (typeof item === 'string' && item.trim()) {
        out.push(item as string)
      }
    }
    return out
  }
  if (typeof value === 'number' || typeof value === 'boolean') {
    return [String(value)]
  }
  return []
}

// NetworkKit exposes headers as an Object and RCP as a typed record. Normalize
// both to lower-case string arrays so repeated headers (notably Set-Cookie)
// keep their separate lines instead of being merged into one comma string.
export function normalizeHeaders(raw: Object | undefined): Record<string, string[]> {
  const out: Record<string, string[]> = {}
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return out
  }
  const record = raw as Record<string, Object>
  const keys = Object.keys(record)
  for (const key of keys) {
    const name = key.trim().toLowerCase()
    if (!name) {
      continue
    }
    const values = headerValues(record[key])
    if (!values.length) {
      continue
    }
    const existing = out[name]
    out[name] = existing ? existing.concat(values) : values
  }
  return out
}

// One scope per foreground operation or client lifetime. A cancelled scope
// stays closed, including for requests that were waiting for a DPoP proof.
export class RequestScope {
  private closed: boolean = false
  private cleanup: Set<() => void> = new Set()

  check(): void {
    if (this.closed) {
      throw new Error('连接已断开，请求已取消')
    }
  }

  track(close: () => void): () => void {
    this.check()
    this.cleanup.add(close)
    return () => {
      if (this.cleanup.delete(close)) {
        close()
      }
    }
  }

  untrack(close: () => void): void {
    this.cleanup.delete(close)
  }

  cancel(): void {
    this.closed = true
    const pending = Array.from(this.cleanup)
    this.cleanup.clear()
    for (const close of pending) {
      try {
        close()
      } catch {
        // A closed transport must not prevent cleanup of the others.
      }
    }
  }
}

// Keep status codes for protocol-specific handling. Never propagate transport
// exceptions, which can contain a request URL or response body.
function networkError(e: Object): Error {
  const code = (e as Record<string, Object>)?.['code']
  const suffix = typeof code === 'number' && Number.isFinite(code) ? '（错误码 ' + code + '）' : ''
  return new Error('网络请求失败' + suffix + '，请检查地址和网络连接')
}

export async function connectRequest(method: string, target: string, headers: Record<string, string>,
  body?: string, limit: number = 1024 * 1024, scope: RequestScope = new RequestScope()): Promise<ConnectResult> {
  scope.check()
  if (!target.startsWith('https://') || !normalizeHtu(target)) {
    throw new Error('请求地址必须使用 HTTPS')
  }
  const cleanHeaders: Record<string, string> = {}
  for (const key of Object.keys(headers)) {
    const value = headers[key]
    if (typeof value === 'string' && value.trim().length > 0) {
      cleanHeaders[key] = value
    }
  }
  if (deviceInfo.sdkApiVersion < 23) {
    // NetworkKit only gained maxRedirects in API 23. RemoteCommunicationKit
    // also allows redirect-free requests on the minimum supported API 15.
    try {
      const session = rcp.createSession()
      const release = scope.track(() => session.close())
      try {
        const request = new rcp.Request(target, method === 'POST' ? 'POST' : 'GET', cleanHeaders,
          typeof body === 'string' && body.length > 0 ? body : undefined)
        request.configuration = { transfer: { autoRedirect: false, timeout: { connectMs: 10000, transferMs: 15000 } } }
        const response = await session.fetch(request)
        scope.check()
        if ((response.body?.byteLength ?? 0) > limit) {
          throw new Error('响应过大')
        }
        const responseHeaders = normalizeHeaders(response.headers as Object)
        if (!responseHeaders['set-cookie'] && Array.isArray(response.cookies)) {
          const lines: string[] = []
          for (const cookie of response.cookies) {
            if (cookie && typeof cookie.name === 'string' && cookie.name) {
              lines.push(cookie.name + '=' + (cookie.value ?? ''))
            }
          }
          if (lines.length) {
            responseHeaders['set-cookie'] = lines
          }
        }
        return { status: response.statusCode, raw: response.toString() ?? '', headers: responseHeaders }
      } finally {
        release()
      }
    } catch (e) {
      scope.check()
      throw networkError(e as Object)
    }
  }
  const req = http.createHttp()
  const release = scope.track(() => req.destroy())
  try {
    const options: http.HttpRequestOptions = {
      method: method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
      header: cleanHeaders,
      usingCache: false,
      connectTimeout: 15000,
      readTimeout: 25000,
      maxLimit: limit,
      expectDataType: http.HttpDataType.STRING
    }
    if (typeof body === 'string' && body.length > 0) {
      options.extraData = body
    }
    if (deviceInfo.sdkApiVersion >= 23) {
      options.maxRedirects = 0
    }
    const result = await req.request(target, options)
    scope.check()
    const responseHeaders = normalizeHeaders(result.header as Object)
    if (!responseHeaders['set-cookie'] && typeof result.cookies === 'string' && result.cookies.trim()) {
      responseHeaders['set-cookie'] = [result.cookies]
    }
    return { status: result.responseCode, raw: result.result as string, headers: responseHeaders }
  } catch (e) {
    scope.check()
    throw networkError(e as Object)
  } finally {
    release()
  }
}

export function parseResponse(raw: string): Object {
  try {
    const value = JSON.parse(raw) as Object
    if (value && typeof value === 'object' && !Array.isArray(value)) {
      return value
    }
  } catch {
    // Do not surface the parser's input.
  }
  throw new Error('服务响应格式无效')
}
