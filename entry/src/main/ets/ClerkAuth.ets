import type { common } from '@kit.AbilityKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'
import { bytesToBase64Url, normalizeHtu, sha256Bytes } from './Dpop'
import { RequestScope, connectRequest, parseResponse, secureOrigin } from './ConnectHttp'
import { requireToken } from './ConnectAuth'

export const CALLBACK: string = 't3companion://oauth/callback'
export interface ConnectSettings {
  relay: string
  issuer: string
  clientId: string
}

export function publicSettings(value: ConnectSettings): ConnectSettings {
  const clientId = value.clientId.trim()
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(clientId) || /^(sk_|pk_|oat_|eyJ)/.test(clientId)) {
    throw new Error('请输入 Clerk 公开 OAuth Client ID')
  }
  return { relay: secureOrigin(value.relay), issuer: secureOrigin(value.issuer), clientId: clientId }
}

interface Metadata {
  issuer: string
  authorization_endpoint: string
  token_endpoint: string
}

interface ClerkToken {
  access_token: string
  token_type: string
}

export interface ClerkAttempt {
  verifier: string
  state: string
  expiresAt: number
  authorizeUrl: string
  tokenUrl: string
  clientId: string
}

function randomString(): string {
  try {
    if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
      // Same versioned syscap annotation as MessageDigest in Dpop.
      // @SuppressWarnings syscap
      const random = cryptoFramework.createRandom()
      // @SuppressWarnings syscap
      return bytesToBase64Url(random.generateRandomSync(32).data)
    }
    throw new Error('设备不支持安全随机数')
  } catch {
    throw new Error('无法生成安全随机数')
  }
}

export async function challenge(verifier: string): Promise<string> {
  if (!/^[a-zA-Z0-9._~-]{43,128}$/.test(verifier)) {
    throw new Error('PKCE 校验码无效')
  }
  return bytesToBase64Url(await sha256Bytes(new util.TextEncoder().encodeInto(verifier)))
}

export async function prepareLogin(config: ConnectSettings, scope?: RequestScope): Promise<ClerkAttempt> {
  const settings = publicSettings(config)
  const discovery = await connectRequest('GET', settings.issuer + '/.well-known/oauth-authorization-server', {}, undefined, undefined, scope)
  if (discovery.status !== 200) {
    throw new Error('无法获取 Clerk OAuth 配置')
  }
  const meta = parseResponse(discovery.raw) as Metadata
  if (typeof meta.issuer !== 'string' || typeof meta.authorization_endpoint !== 'string' ||
    typeof meta.token_endpoint !== 'string' || secureOrigin(meta.issuer) !== settings.issuer ||
    normalizeHtu(meta.authorization_endpoint) !== meta.authorization_endpoint ||
    normalizeHtu(meta.token_endpoint) !== meta.token_endpoint ||
    !meta.token_endpoint.startsWith(settings.issuer + '/')) {
    throw new Error('Clerk OAuth 端点无效')
  }
  const verifier = randomString()
  const state = randomString()
  const authorizeUrl = meta.authorization_endpoint + '?response_type=code&scope=openid' +
    '&client_id=' + encodeURIComponent(settings.clientId) + '&redirect_uri=' + encodeURIComponent(CALLBACK) +
    '&code_challenge_method=S256&code_challenge=' + await challenge(verifier) + '&state=' + state
  return { verifier: verifier, state: state, expiresAt: Date.now() + 600000,
    authorizeUrl: authorizeUrl, tokenUrl: meta.token_endpoint, clientId: settings.clientId }
}

export async function launchLogin(context: common.UIAbilityContext, attempt: ClerkAttempt): Promise<void> {
  try {
    await context.startAbility({
      action: 'ohos.want.action.viewData', entities: ['entity.system.browsable'], uri: attempt.authorizeUrl
    })
  } catch {
    throw new Error('无法打开系统浏览器')
  }
}

export function parseCallback(uri: string, expected: string): string {
  const invalid = new Error('Clerk 回调无效，请重新登录')
  if (!expected || uri.length > 8192 || !uri.startsWith(CALLBACK + '?') || uri.includes('#')) {
    throw invalid
  }
  const params = new Map<string, string>()
  try {
    for (const field of uri.substring(CALLBACK.length + 1).split('&')) {
      const split = field.indexOf('=')
      const key = decodeURIComponent(field.slice(0, split))
      if (split < 1 || params.has(key)) {
        throw invalid
      }
      params.set(key, decodeURIComponent(field.slice(split + 1).replace(/\+/g, ' ')))
    }
  } catch {
    throw invalid
  }
  if (params.get('state') !== expected) {
    throw new Error('登录状态不匹配，请重新登录')
  }
  if (params.has('error')) {
    throw new Error('Clerk 登录已取消或被拒绝')
  }
  return requireToken(params.get('code') ?? '')
}

export async function finishLogin(attempt: ClerkAttempt, uri: string, scope?: RequestScope): Promise<string> {
  if (attempt.expiresAt <= Date.now()) {
    throw new Error('登录已过期，请重新登录')
  }
  const code = parseCallback(uri, attempt.state)
  attempt.expiresAt = 0
  const body = 'grant_type=authorization_code&code=' + encodeURIComponent(code) +
    '&client_id=' + encodeURIComponent(attempt.clientId) + '&redirect_uri=' + encodeURIComponent(CALLBACK) +
    '&code_verifier=' + attempt.verifier
  const result = await connectRequest('POST', attempt.tokenUrl,
    { 'Content-Type': 'application/x-www-form-urlencoded' }, body, undefined, scope)
  if (result.status !== 200) {
    throw new Error('Clerk 授权码交换失败，请检查公开客户端和回调配置')
  }
  const token = parseResponse(result.raw) as ClerkToken
  if (token.token_type?.toLowerCase() !== 'bearer' ||
    !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(token.access_token)) {
    throw new Error('需要 Relay 接受的 Clerk JWT，请改用已有会话')
  }
  return requireToken(token.access_token)
}
