import { RequestScope, connectRequest, parseResponse, secureOrigin } from './ConnectHttp'
import { HuksDpopSigner } from './Dpop'
import type { RelayDpopTokenResponse } from './ConnectAuth'
import { ConnectAuth, dpopHeaders, exchangeForm, requireToken, validateToken } from './ConnectAuth'

export interface RelayEndpoint {
  httpBaseUrl: string
  wsBaseUrl: string
  providerKind: string
}

export interface RelayEnvironmentRecord {
  environmentId: string
  label: string
  endpoint: RelayEndpoint
  linkedAt: string
}

interface RelayEnvironmentsEnvelope {
  environments: RelayEnvironmentRecord[]
}

export interface RelayConnectResponse {
  environmentId: string
  endpoint: RelayEndpoint
  credential: string
  expiresAt: string
}

interface ErrorPayload {
  _tag?: string
  code?: string
  reason?: string
  traceId?: string
  dpopFailureReason?: string
  endpointFailure?: string
  endpointStatus?: number
}

export class RelayError extends Error {
  status: number
  details: ErrorPayload

  constructor(status: number, details: ErrorPayload, message: string) {
    super(message + ' (HTTP ' + status + ')')
    this.status = status
    this.details = details
  }

  rejectedToken(): boolean {
    return this.status === 401 && this.details._tag === 'RelayAuthInvalidError' &&
      this.details.code === 'auth_invalid' && this.details.reason === 'invalid_bearer'
  }
}

export function relayError(status: number, raw: string): RelayError {
  let details: ErrorPayload = {}
  try {
    details = (JSON.parse(raw) as ErrorPayload) ?? {}
  } catch {
    // Never include raw responses or credentials in errors.
  }
  let message = 'Relay 请求失败'
  switch (details.code) {
    case 'auth_invalid':
      message = details.reason === 'invalid_dpop' ? 'DPoP 验证失败' : 'Relay 认证失败'
      break
    case 'environment_connect_not_authorized':
      message = '没有连接此环境的权限'
      break
    case 'environment_endpoint_unavailable':
      message = '环境端点不可用'
      break
    case 'environment_endpoint_timed_out':
      message = '环境端点响应超时'
      break
    case 'internal_error':
      message = 'Relay 服务内部错误'
      break
  }
  return new RelayError(status, details, message)
}

function nonBlank(value: string): boolean {
  return typeof value === 'string' && !!value.trim()
}

function validEndpoint(endpoint: RelayEndpoint): boolean {
  return !!endpoint && nonBlank(endpoint.httpBaseUrl) && nonBlank(endpoint.wsBaseUrl) &&
    ['manual', 'cloudflare_tunnel', 't3_relay'].includes(endpoint.providerKind)
}

export class RelayClient {
  private baseUrl: string
  private signer: HuksDpopSigner
  private auth: ConnectAuth
  private generation: number = 0
  private requests: RequestScope = new RequestScope()

  constructor(relayUrl: string, signer: HuksDpopSigner = new HuksDpopSigner(), auth: ConnectAuth = new ConnectAuth()) {
    this.baseUrl = secureOrigin(relayUrl)
    this.signer = signer
    this.auth = auth
  }

  origin(): string {
    return this.baseUrl
  }

  getSigner(): HuksDpopSigner {
    return this.signer
  }

  resetTokenCache(): void {
    this.generation++
    this.requests.cancel()
    this.requests = new RequestScope()
    this.auth.resetTokenCache()
  }

  private checkSession(version: number): void {
    if (version !== this.generation) {
      throw new Error('Relay 会话已断开')
    }
  }

  async exchangeDpopAccessToken(clerkToken: string, scopes: string[]): Promise<RelayDpopTokenResponse> {
    const url = this.baseUrl + '/v1/client/dpop-token'
    const version = this.generation
    const body = exchangeForm(this.baseUrl, clerkToken, scopes)
    const proof = await this.signer.createProof({ method: 'POST', url: url })
    this.checkSession(version)
    const raw = await this.request('POST', url, {
      'Content-Type': 'application/x-www-form-urlencoded',
      'dpop': proof
    }, body)
    this.checkSession(version)
    return validateToken(parseResponse(raw) as RelayDpopTokenResponse, scopes)
  }

  async listEnvironments(clerkToken: string): Promise<RelayEnvironmentRecord[]> {
    const version = this.generation
    const raw = await this.request('GET', this.baseUrl + '/v1/environments', {
      'authorization': 'Bearer ' + requireToken(clerkToken)
    })
    this.checkSession(version)
    const parsed = parseResponse(raw) as RelayEnvironmentsEnvelope
    if (!Array.isArray(parsed?.environments) || parsed.environments.some((e: RelayEnvironmentRecord) =>
      !e || !nonBlank(e.environmentId) || !nonBlank(e.label) || !nonBlank(e.linkedAt) || !validEndpoint(e.endpoint))) {
      throw new Error('Relay 环境列表格式错误')
    }
    return parsed.environments
  }

  async checkReadiness(clerkToken: string): Promise<RelayEnvironmentRecord[]> {
    const version = this.generation
    const environments = await this.listEnvironments(clerkToken)
    this.checkSession(version)
    const thumbprint = await this.signer.thumbprint()
    this.checkSession(version)
    const scopes = ['environment:connect']
    await this.auth.obtain(this.baseUrl, clerkToken, thumbprint, scopes,
      () => this.exchangeDpopAccessToken(clerkToken, scopes))
    this.checkSession(version)
    return environments
  }

  async connectWithSession(environmentId: string, clerkToken: string, deviceId?: string): Promise<RelayConnectResponse> {
    const version = this.generation
    const scopes = ['environment:connect']
    const thumbprint = await this.signer.thumbprint()
    for (let attempt = 0; attempt < 2; attempt++) {
      this.checkSession(version)
      const token = await this.auth.obtain(this.baseUrl, clerkToken, thumbprint, scopes,
        () => this.exchangeDpopAccessToken(clerkToken, scopes))
      this.checkSession(version)
      try {
        const response = await this.connectEnvironment(environmentId, token, deviceId)
        this.checkSession(version)
        return response
      } catch (e) {
        if (!(e instanceof RelayError) || !e.rejectedToken()) {
          throw e as Error
        }
        this.auth.invalidate(token)
        if (attempt === 1) {
          throw e
        }
      }
    }
    throw new Error('Relay 认证失败')
  }

  async connectEnvironment(environmentId: string, dpopAccessToken: string,
    deviceId?: string): Promise<RelayConnectResponse> {
    if (!environmentId.trim() || environmentId === '.' || environmentId === '..') {
      throw new Error('环境标识无效')
    }
    const version = this.generation
    const url = this.baseUrl + '/v1/environments/' + encodeURIComponent(environmentId) + '/connect'
    const thumbprint = await this.signer.thumbprint()
    const proof = await this.signer.createProof({
      method: 'POST', url: url, accessToken: requireToken(dpopAccessToken)
    })
    this.checkSession(version)
    const headers = dpopHeaders(dpopAccessToken, proof)
    headers['Content-Type'] = 'application/json'
    // Match managedRelay.ts, which uses the accepted clientKeyThumbprint alias.
    const body = JSON.stringify({ clientKeyThumbprint: thumbprint, deviceId: deviceId?.trim() || undefined })
    const raw = await this.request('POST', url, headers, body)
    this.checkSession(version)
    const data = parseResponse(raw) as RelayConnectResponse
    if (data?.environmentId !== environmentId || !validEndpoint(data.endpoint) ||
      !data.endpoint.httpBaseUrl.trim().startsWith('https://') || !data.endpoint.wsBaseUrl.startsWith('wss://') ||
      !nonBlank(data.credential) || !nonBlank(data.expiresAt)) {
      throw new Error('Relay 环境凭据格式错误')
    }
    return data
  }

  private async request(method: string, url: string, headers: Record<string, string>, body?: string): Promise<string> {
    const result = await connectRequest(method, url, headers, body, undefined, this.requests)
    if (result.status < 200 || result.status >= 300) {
      throw relayError(result.status, result.raw)
    }
    return result.raw
  }
}
