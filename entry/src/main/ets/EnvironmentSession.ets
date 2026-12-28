import type { RelayConnectResponse } from './Relay'
import type { RelayDpopTokenResponse } from './ConnectAuth'
import { dpopHeaders, requireToken } from './ConnectAuth'
import { RequestScope, connectRequest, parseResponse, secureOrigin } from './ConnectHttp'
import { HuksDpopSigner, normalizeHtu } from './Dpop'

interface Descriptor {
  environmentId: string
}

interface Ticket {
  ticket: string
  expiresAt: string
}

interface EnvironmentError {
  code?: string
}

function validUntil(value: string): boolean {
  return typeof value === 'string' && Date.parse(value) > Date.now()
}

function socketBase(ws: string): string {
  // rpcSocketUrl replaces only the root path. A trailing slash on a custom
  // route is significant for both the upgrade and its proof.
  const https = normalizeHtu(ws.replace(/^wss:/, 'https:'))
  if (!https || !/^wss:\/\/[a-zA-Z0-9.-]+(:[0-9]{1,5})?(\/[a-zA-Z0-9._~/-]*)?$/.test(ws) ||
    /\/\.{1,2}(\/|$)/.test(ws)) {
    throw new Error('环境 WebSocket 地址无效')
  }
  const base = https.replace(/^https:/, 'wss:')
  return base.indexOf('/', 6) === base.length - 1 ? base + 'ws' : base
}

// Relay credentials are single-use. Only a verified environment receives one,
// and only its own access token can authorize inbox reads and RPC tickets.
export class EnvironmentSession {
  readonly origin: string
  onExpired?: () => void
  private socket: string
  private signer: HuksDpopSigner
  private access: string
  private expiresAt: number

  private constructor(origin: string, socket: string, signer: HuksDpopSigner, access: string, expiresAt: number) {
    this.origin = origin
    this.socket = socket
    this.signer = signer
    this.access = access
    this.expiresAt = expiresAt
  }

  static async open(expectedId: string, link: RelayConnectResponse, signer: HuksDpopSigner,
    scope?: RequestScope): Promise<EnvironmentSession> {
    if (expectedId !== link.environmentId || !validUntil(link.expiresAt)) {
      throw new Error('环境标识不匹配或临时凭据已过期，请重试')
    }
    const origin = secureOrigin(link.endpoint.httpBaseUrl)
    const socket = socketBase(link.endpoint.wsBaseUrl)
    const descriptor = await connectRequest('GET', origin + '/.well-known/t3/environment', {}, undefined, undefined, scope)
    if (descriptor.status !== 200 || (parseResponse(descriptor.raw) as Descriptor).environmentId !== expectedId) {
      throw new Error('无法核实目标环境，请重新同步')
    }

    const url = origin + '/oauth/token'
    const proof = await signer.createProof({ method: 'POST', url: url })
    const body = 'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:token-exchange') +
      '&subject_token=' + encodeURIComponent(requireToken(link.credential)) +
      '&subject_token_type=' + encodeURIComponent('urn:t3:params:oauth:token-type:environment-bootstrap') +
      '&requested_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:access_token') +
      '&client_device_type=mobile&client_os=HarmonyOS&client_label=T3+Companion'
    const now = Date.now()
    const result = await connectRequest('POST', url,
      { 'Content-Type': 'application/x-www-form-urlencoded', 'dpop': proof }, body, undefined, scope)
    if (result.status === 403 && (parseResponse(result.raw) as EnvironmentError).code === 'connect_approval_pending') {
      throw new Error('请在电脑端批准此设备，然后重新选择环境')
    }
    if (result.status !== 200) {
      throw new Error('环境认证失败（HTTP ' + result.status + '）')
    }
    const token = parseResponse(result.raw) as RelayDpopTokenResponse
    if (token.token_type !== 'DPoP' || token.issued_token_type !== 'urn:ietf:params:oauth:token-type:access_token' ||
      !Number.isSafeInteger(token.expires_in) || token.expires_in <= 0 || !token.scope?.trim()) {
      throw new Error('环境未返回有效的 DPoP 凭据')
    }
    return new EnvironmentSession(origin, socket, signer, requireToken(token.access_token), now + token.expires_in * 1000)
  }

  private expired(): Error {
    this.onExpired?.()
    return new Error('环境会话已过期，请重新连接')
  }

  private async headers(method: string, url: string): Promise<Record<string, string>> {
    if (Date.now() >= this.expiresAt) {
      throw this.expired()
    }
    const proof = await this.signer.createProof({ method: method, url: url, accessToken: this.access })
    return dpopHeaders(this.access, proof)
  }

  async read(path: string, scope?: RequestScope): Promise<string> {
    const url = this.origin + '/api/orchestration/' + path
    const headers = await this.headers('GET', url)
    headers['x-t3-orchestration-protocol'] = '2'
    const result = await connectRequest('GET', url, headers, undefined, 32 * 1024 * 1024, scope)
    if (result.status === 401) {
      throw this.expired()
    }
    if (result.status !== 200) {
      throw new Error('主机返回 HTTP ' + result.status)
    }
    return result.raw
  }

  async socketUrl(scope?: RequestScope): Promise<string> {
    const base = this.origin + '/api/auth/websocket-ticket'
    let result = await connectRequest('POST', base + '/rpc', await this.headers('POST', base + '/rpc'),
      undefined, undefined, scope)
    if (result.status === 404) {
      result = await connectRequest('POST', base, await this.headers('POST', base), undefined, undefined, scope)
    }
    if (result.status === 401) {
      throw this.expired()
    }
    if (result.status !== 200) {
      throw new Error('环境未签发 WebSocket 票据')
    }
    const issued = parseResponse(result.raw) as Ticket
    const ticket = requireToken(issued.ticket)
    if (!validUntil(issued.expiresAt)) {
      throw new Error('WebSocket 票据已过期')
    }
    const proof = await this.signer.createProof({
      method: 'GET', url: this.socket.replace(/^wss:/, 'https:'), accessToken: ticket
    })
    scope?.check()
    if (!validUntil(issued.expiresAt)) {
      throw new Error('WebSocket 票据已过期')
    }
    return this.socket + '?orchestrationProtocol=2&wsTicket=' + encodeURIComponent(ticket) +
      '&dpop=' + encodeURIComponent(proof)
  }
}
