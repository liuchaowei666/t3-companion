const ACCESS_TYPE: string = 'urn:ietf:params:oauth:token-type:access_token'
const SCOPES: string[] = ['environment:connect', 'environment:status', 'mobile:registration']

export interface RelayDpopTokenResponse {
  access_token: string
  issued_token_type: string
  token_type: string
  expires_in: number
  scope: string
}

export function requireToken(token: string): string {
  if (!token || typeof token !== 'string' || /[^\x21-\x7e]/.test(token)) {
    throw new Error('无效的认证令牌')
  }
  return token
}

function validateScopes(scopes: string[]): void {
  if (!scopes.length || scopes.some((s: string) => !SCOPES.includes(s))) {
    throw new Error('Relay 授权范围无效')
  }
}

export function scopeKey(scopes: string[]): string {
  validateScopes(scopes)
  return Array.from(new Set<string>(scopes)).sort().join(' ')
}

export function exchangeForm(resource: string, clerkToken: string, scopes: string[]): string {
  validateScopes(scopes)
  if (new Set<string>(scopes).size !== scopes.length) {
    throw new Error('Relay 授权范围重复')
  }
  return 'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:token-exchange') +
    '&subject_token=' + encodeURIComponent(requireToken(clerkToken)) +
    '&subject_token_type=' + encodeURIComponent('urn:ietf:params:oauth:token-type:jwt') +
    '&requested_token_type=' + encodeURIComponent(ACCESS_TYPE) +
    '&resource=' + encodeURIComponent(resource) +
    '&scope=' + encodeURIComponent(scopes.join(' ')).replace(/%20/g, '+') +
    '&client_id=t3-mobile'
}

export function validateToken(token: RelayDpopTokenResponse, scopes: string[]): RelayDpopTokenResponse {
  if (token.token_type !== 'DPoP' || token.issued_token_type !== ACCESS_TYPE ||
    !Number.isSafeInteger(token.expires_in) || token.expires_in <= 0 || typeof token.scope !== 'string' ||
    scopeKey(token.scope.split(' ')) !== scopeKey(scopes)) {
    throw new Error('Relay 返回的令牌类型、有效期或授权范围不匹配')
  }
  requireToken(token.access_token)
  return token
}

export function dpopHeaders(token: string, proof: string): Record<string, string> {
  return { 'authorization': 'DPoP ' + requireToken(token), 'dpop': requireToken(proof) }
}

interface AccessToken {
  value: string
  expiresAt: number
}

// One active login per client. Bind the cache to the exact Clerk session,
// relay origin, proof key and scope set. A rotated session forces exchange.
export class ConnectAuth {
  private generation: number = 0
  private key: string = ''
  private token?: AccessToken
  private pending?: Promise<string>

  resetTokenCache(): void {
    this.generation++
    this.key = ''
    this.token = undefined
    this.pending = undefined
  }

  invalidate(token: string): void {
    if (this.token?.value === token) {
      this.token = undefined
    }
  }

  async obtain(origin: string, session: string, thumbprint: string, scopes: string[],
    exchange: () => Promise<RelayDpopTokenResponse>): Promise<string> {
    const key = JSON.stringify([origin, requireToken(session), thumbprint, scopeKey(scopes)])
    if (this.key !== key) {
      this.resetTokenCache()
      this.key = key
    }
    const now = Date.now()
    if (this.token && this.token.expiresAt > now + 5000) {
      return this.token.value
    }
    if (this.pending) {
      return this.pending
    }
    const version = this.generation
    this.pending = exchange().then((response: RelayDpopTokenResponse) => {
      if (version !== this.generation) {
        throw new Error('Relay 会话已断开')
      }
      const checked = validateToken(response, scopes)
      this.token = { value: checked.access_token, expiresAt: now + checked.expires_in * 1000 }
      return checked.access_token
    }).finally(() => {
      if (version === this.generation) {
        this.pending = undefined
      }
    })
    return this.pending
  }
}
