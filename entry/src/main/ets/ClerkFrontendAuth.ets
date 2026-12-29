import type { ConnectResult } from './ConnectHttp'
import { RequestScope, connectRequest, parseResponse, secureOrigin } from './ConnectHttp'

export const DEFAULT_CLERK_FRONTEND_URL: string = 'https://clerk.t3.codes'
export const DEFAULT_CLERK_JWT_TEMPLATE: string = 't3-relay'
export const CLERK_SESSION_EXPIRED: string = 'Clerk 登录已过期，请重新登录'

export type ClerkFactorStrategy = 'email_code' | 'password'

export interface ClerkSignInState {
  signInId: string
  status: string
  email: string
  emailAddressId?: string
  secondFactorEmailAddressId?: string
  clientToken?: string
  supportsEmailCode: boolean
  supportsPassword: boolean
  requiresSecondFactor: boolean
  secondFactors: string[]
  sessionId?: string
}

interface ClerkFactor {
  strategy?: string
  email_address_id?: string
}

interface ClerkSignInPayload {
  id?: string
  status?: string
  supported_first_factors?: ClerkFactor[]
  supported_second_factors?: ClerkFactor[]
  created_session_id?: string
}

interface ClerkErrorItem {
  message?: string
  long_message?: string
  code?: string
}

interface ClerkClientPayload {
  last_active_session_id?: string
  token?: string
}

interface ClerkResponseEnvelope {
  response?: ClerkSignInPayload
  client?: ClerkClientPayload
  errors?: ClerkErrorItem[]
  jwt?: string
}

function formEncode(entries: Array<[string, string]>): string {
  return entries.map((pair: [string, string]) =>
    encodeURIComponent(pair[0]) + '=' + encodeURIComponent(pair[1])).join('&')
}

function clerkErrorCode(raw: string): string {
  try {
    const parsed = parseResponse(raw) as ClerkResponseEnvelope
    const first = parsed.errors && parsed.errors.length > 0 ? parsed.errors[0] : undefined
    return typeof first?.code === 'string' ? first.code : ''
  } catch {
    return ''
  }
}

// Clerk returns English prose. Keep user-facing errors Chinese and never echo
// identifiers, passwords, codes or raw response bodies.
function clerkError(raw: string, fallback: string, status?: number): string {
  const code = clerkErrorCode(raw)
  if (code === 'form_identifier_not_found') {
    return '未找到该邮箱对应的账号，请检查邮箱或先注册'
  }
  if (code === 'form_identifier_invalid') {
    return '邮箱格式无效，请检查后重试'
  }
  if (code === 'form_code_incorrect' || code === 'verification_failed' || code === 'verification_expired' ||
    code === 'form_code_expired') {
    return '验证码错误或已过期，请重新输入或重新发送'
  }
  if (code === 'verification_attempts_exceeded') {
    return '验证码尝试次数过多，请稍后重新发送'
  }
  if (code === 'form_password_incorrect' || code === 'form_password_compromised' ||
    code === 'form_password_pwned' || code === 'form_password_validation_failed') {
    return '密码错误，请重试'
  }
  if (code === 'strategy_not_allowed') {
    return '该账号未启用此登录方式，请改用其他登录方式'
  }
  if (code === 'session_exists') {
    return '当前会话状态已变化，请重新登录'
  }
  if (code === 'too_many_requests' || code === 'rate_limit_exceeded' || code === 'rate_limited') {
    return '请求过于频繁，请稍后再试'
  }
  if (code === 'user_locked' || code === 'session_locked') {
    return '账号暂时被锁定，请稍后再试'
  }
  if (code === 'requires_captcha' || code === 'captcha_invalid' || code === 'captcha_missing') {
    return '需要完成人机验证，请改用高级选项中的浏览器登录'
  }
  if (code === 'session_reverification_required' || code === 'session_expired' ||
    code === 'authentication_invalid') {
    return CLERK_SESSION_EXPIRED
  }
  if (code === 'user_banned' || code === 'user_disabled') {
    return '账号不可用，请联系管理员'
  }
  if (code === 'form_param_missing' || code === 'form_param_format_invalid' ||
    code === 'form_param_nil' || code === 'form_param_type_invalid') {
    return '请输入完整且格式正确的内容'
  }
  if (!code && status === 429) {
    return '请求过于频繁，请稍后再试'
  }
  return fallback
}

function parseSignInState(email: string, raw: string, clientToken?: string,
  previous?: ClerkSignInState): ClerkSignInState {
  const envelope = parseResponse(raw) as ClerkResponseEnvelope
  const resp = envelope.response
  const id = typeof resp?.id === 'string' && resp.id ? resp.id : (previous?.signInId ?? '')
  const status = typeof resp?.status === 'string' && resp.status ? resp.status : (previous?.status ?? '')
  const hasFactors = Array.isArray(resp?.supported_first_factors)
  const factors = hasFactors ? (resp?.supported_first_factors ?? []) : []
  const supportsEmailCode = hasFactors
    ? factors.some((f: ClerkFactor) => f.strategy === 'email_code')
    : (previous?.supportsEmailCode ?? false)
  const emailCodeFactor = factors.find((f: ClerkFactor) => f.strategy === 'email_code' &&
    typeof f.email_address_id === 'string' && f.email_address_id.length > 0)
  const emailAddressId = emailCodeFactor?.email_address_id ?? previous?.emailAddressId
  const supportsPassword = hasFactors
    ? factors.some((f: ClerkFactor) => f.strategy === 'password')
    : (previous?.supportsPassword ?? false)
  const secondEmail = resp?.supported_second_factors?.find((f: ClerkFactor) => f.strategy === 'email_code' &&
    typeof f.email_address_id === 'string' && f.email_address_id.length > 0)
  const hasSecondFactors = Array.isArray(resp?.supported_second_factors)
  let secondFactors: string[] = previous?.secondFactors ?? []
  if (hasSecondFactors) {
    const parsed: string[] = []
    for (const factor of resp?.supported_second_factors ?? []) {
      const strategy = factor.strategy
      if (typeof strategy === 'string' && /^[a-z0-9_]+$/.test(strategy) && parsed.indexOf(strategy) < 0) {
        parsed.push(strategy)
      }
    }
    secondFactors = parsed.length > 0 || (previous?.secondFactors?.length ?? 0) === 0
      ? parsed : (previous?.secondFactors ?? [])
  }
  const sessionId = typeof resp?.created_session_id === 'string' && resp.created_session_id
    ? resp.created_session_id
    : (typeof envelope.client?.last_active_session_id === 'string' && envelope.client.last_active_session_id
      ? envelope.client.last_active_session_id
      : previous?.sessionId)
  const token = typeof envelope.client?.token === 'string' && envelope.client.token
    ? envelope.client.token
    : clientToken
  return {
    signInId: id,
    status: status,
    email: email,
    emailAddressId: emailAddressId,
    secondFactorEmailAddressId: secondEmail?.email_address_id ?? previous?.secondFactorEmailAddressId,
    clientToken: token,
    supportsEmailCode: supportsEmailCode,
    supportsPassword: supportsPassword,
    requiresSecondFactor: status === 'needs_second_factor',
    secondFactors: secondFactors,
    sessionId: sessionId
  }
}

function responseHeader(headers: Record<string, string[]>, name: string): string {
  const values = headers[name]
  if (!values || !values.length) {
    return ''
  }
  for (const value of values) {
    if (value.trim()) {
      return value.trim()
    }
  }
  return ''
}

// In-memory cookies for one Clerk Frontend origin. Cookie values are never
// persisted or logged. Server-side deletion attributes remove entries.
export class ClerkCookieJar {
  private origin: string
  private cookies: Map<string, string> = new Map()

  constructor(origin: string) {
    this.origin = origin
  }

  update(origin: string, setCookies: string[]): void {
    if (origin !== this.origin) {
      return
    }
    for (const line of setCookies) {
      this.ingest(line)
    }
  }

  private ingest(line: string): void {
    const parts = line.split(';')
    if (!parts.length) {
      return
    }
    const first = parts[0].trim()
    const eq = first.indexOf('=')
    if (eq <= 0) {
      return
    }
    const name = first.substring(0, eq).trim()
    const value = first.substring(eq + 1).trim()
    if (!name || !/^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/.test(name)) {
      return
    }
    let remove = false
    for (let i = 1; i < parts.length; i++) {
      const attr = parts[i].trim()
      const sep = attr.indexOf('=')
      const key = (sep >= 0 ? attr.substring(0, sep) : attr).trim().toLowerCase()
      const val = sep >= 0 ? attr.substring(sep + 1).trim() : ''
      if (key === 'max-age') {
        const seconds = Number(val)
        if (Number.isFinite(seconds) && seconds <= 0) {
          remove = true
        }
      } else if (key === 'expires') {
        const expiresAt = Date.parse(val)
        if (Number.isFinite(expiresAt) && expiresAt <= Date.now()) {
          remove = true
        }
      }
    }
    if (remove || !value) {
      this.cookies.delete(name)
      return
    }
    this.cookies.set(name, value)
  }

  get(name: string): string | undefined {
    return this.cookies.get(name)
  }

  header(): string {
    const pairs: string[] = []
    this.cookies.forEach((value: string, name: string) => {
      pairs.push(name + '=' + value)
    })
    return pairs.join('; ')
  }

  clear(): void {
    this.cookies.clear()
  }
}

/**
 * Direct Clerk Frontend API v1 sign-in (email OTP / password) without OAuth
 * callback allowlists. Never logs emails, verification codes, passwords, or JWTs.
 */
export class ClerkFrontendClient {
  private baseUrl: string
  private template: string
  private jar: ClerkCookieJar
  private rotatedAuth: string = ''

  constructor(frontendUrl: string = DEFAULT_CLERK_FRONTEND_URL, jwtTemplate: string = DEFAULT_CLERK_JWT_TEMPLATE) {
    this.baseUrl = secureOrigin(frontendUrl)
    const tpl = jwtTemplate.trim()
    if (!/^[a-zA-Z0-9._-]{1,64}$/.test(tpl)) {
      throw new Error('Clerk JWT 模板名称无效')
    }
    this.template = tpl
    this.jar = new ClerkCookieJar(this.baseUrl)
  }

  clearSession(): void {
    this.jar.clear()
    this.rotatedAuth = ''
  }

  private effectiveToken(fallback?: string): string | undefined {
    if (this.rotatedAuth) {
      return this.rotatedAuth
    }
    if (fallback) {
      return fallback
    }
    return this.jar.get('__client')
  }

  private headers(clientToken?: string): Record<string, string> {
    const out: Record<string, string> = {
      'Content-Type': 'application/x-www-form-urlencoded'
    }
    const token = this.effectiveToken(clientToken)
    if (token) {
      out['Authorization'] = token
    }
    const cookie = this.jar.header()
    if (cookie) {
      out['Cookie'] = cookie
    }
    return out
  }

  private capture(url: string, res: ConnectResult): void {
    if (!url.startsWith(this.baseUrl + '/')) {
      return
    }
    const setCookies = res.headers['set-cookie']
    if (setCookies && setCookies.length) {
      this.jar.update(this.baseUrl, setCookies)
    }
    const auth = responseHeader(res.headers, 'authorization')
    if (auth) {
      this.rotatedAuth = auth
    }
  }

  private stateFrom(email: string, raw: string, previous?: ClerkSignInState): ClerkSignInState {
    const state = parseSignInState(email, raw, this.effectiveToken(previous?.clientToken), previous)
    if (this.rotatedAuth) {
      state.clientToken = this.rotatedAuth
    }
    return state
  }

  private nativeUrl(path: string): string {
    return this.baseUrl + path + (path.indexOf('?') >= 0 ? '&_is_native=1' : '?_is_native=1')
  }

  async startSignIn(email: string, scope?: RequestScope): Promise<ClerkSignInState> {
    const trimmed = email.trim()
    if (!trimmed || !trimmed.includes('@')) {
      throw new Error('请输入有效的邮箱地址')
    }
    const url = this.nativeUrl('/v1/client/sign_ins')
    const body = formEncode([['identifier', trimmed]])
    const res = await connectRequest('POST', url, this.headers(), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      throw new Error(clerkError(res.raw, '无法发起邮箱登录，请检查邮箱或网络', res.status))
    }
    return this.stateFrom(trimmed, res.raw)
  }

  async sendEmailCode(state: ClerkSignInState, scope?: RequestScope): Promise<ClerkSignInState> {
    if (!state.signInId) {
      throw new Error('登录状态无效，请重新开始')
    }
    const url = this.nativeUrl('/v1/client/sign_ins/' + encodeURIComponent(state.signInId) + '/prepare_first_factor')
    const params: Array<[string, string]> = [['strategy', 'email_code']]
    if (state.emailAddressId !== undefined) {
      params.push(['email_address_id', state.emailAddressId])
    }
    const body = formEncode(params)
    const res = await connectRequest('POST', url, this.headers(state.clientToken), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      const code = clerkErrorCode(res.raw)
      const detail = code && /^[a-z0-9_]{1,48}$/.test(code) ? '（' + code + '）' : (res.status ? '（HTTP ' + res.status + '）' : '')
      throw new Error(clerkError(res.raw, '发送验证码失败' + detail + '，请稍后重试', res.status))
    }
    return this.stateFrom(state.email, res.raw, state)
  }

  async verifyEmailCode(state: ClerkSignInState, code: string, scope?: RequestScope): Promise<ClerkSignInState> {
    const trimmed = code.trim()
    if (!/^[0-9]{4,10}$/.test(trimmed)) {
      throw new Error('请输入正确的邮箱验证码')
    }
    const url = this.nativeUrl('/v1/client/sign_ins/' + encodeURIComponent(state.signInId) + '/attempt_first_factor')
    const params: Array<[string, string]> = [['strategy', 'email_code'], ['code', trimmed]]
    if (state.emailAddressId !== undefined) {
      params.push(['email_address_id', state.emailAddressId])
    }
    const body = formEncode(params)
    const res = await connectRequest('POST', url, this.headers(state.clientToken), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      const code = clerkErrorCode(res.raw)
      const detail = code && /^[a-z0-9_]{1,48}$/.test(code) ? '（' + code + '）' : (res.status ? '（HTTP ' + res.status + '）' : '')
      throw new Error(clerkError(res.raw, '验证码错误或已过期' + detail + '，请重新输入或重新发送', res.status))
    }
    return this.stateFrom(state.email, res.raw, state)
  }

  async verifyPassword(state: ClerkSignInState, password: string, scope?: RequestScope): Promise<ClerkSignInState> {
    if (!password) {
      throw new Error('请输入密码')
    }
    const url = this.nativeUrl('/v1/client/sign_ins/' + encodeURIComponent(state.signInId) + '/attempt_first_factor')
    const body = formEncode([['strategy', 'password'], ['password', password]])
    const res = await connectRequest('POST', url, this.headers(state.clientToken), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      throw new Error(clerkError(res.raw, '密码错误，请重试', res.status))
    }
    return this.stateFrom(state.email, res.raw, state)
  }

  async prepareSecondFactor(state: ClerkSignInState, strategy: string,
    scope?: RequestScope): Promise<ClerkSignInState> {
    if (!state.signInId) {
      throw new Error('登录状态无效，请重新开始')
    }
    if (strategy !== 'email_code' && strategy !== 'phone_code') {
      throw new Error('该两步验证方式无需发送验证码')
    }
    const supported = state.secondFactors ?? []
    if (supported.length > 0 && supported.indexOf(strategy) < 0) {
      throw new Error('该账号不支持所选两步验证方式，请改用其他方式或浏览器登录')
    }
    const url = this.nativeUrl('/v1/client/sign_ins/' + encodeURIComponent(state.signInId) +
      '/prepare_second_factor')
    const params: Array<[string, string]> = [['strategy', strategy]]
    const addressId = state.secondFactorEmailAddressId ?? state.emailAddressId
    if (strategy === 'email_code' && addressId !== undefined) {
      params.push(['email_address_id', addressId])
    }
    const body = formEncode(params)
    const res = await connectRequest('POST', url, this.headers(state.clientToken), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      throw new Error(clerkError(res.raw, '发送两步验证码失败，请稍后重试', res.status))
    }
    return this.stateFrom(state.email, res.raw, state)
  }

  async verifySecondFactor(state: ClerkSignInState, strategy: string, code: string,
    scope?: RequestScope): Promise<ClerkSignInState> {
    if (!state.signInId) {
      throw new Error('登录状态无效，请重新开始')
    }
    if (strategy !== 'totp' && strategy !== 'email_code' && strategy !== 'phone_code') {
      throw new Error('不支持的两步验证方式，请改用浏览器登录')
    }
    const supported = state.secondFactors ?? []
    if (supported.length > 0 && supported.indexOf(strategy) < 0) {
      throw new Error('该账号不支持所选两步验证方式，请改用其他方式或浏览器登录')
    }
    const trimmed = code.trim()
    if (strategy === 'totp') {
      if (!/^[0-9]{6}$/.test(trimmed)) {
        throw new Error('请输入 6 位身份验证器验证码')
      }
    } else if (!/^[0-9]{4,10}$/.test(trimmed)) {
      throw new Error('请输入正确的两步验证码')
    }
    const url = this.nativeUrl('/v1/client/sign_ins/' + encodeURIComponent(state.signInId) +
      '/attempt_second_factor')
    const params: Array<[string, string]> = [['strategy', strategy], ['code', trimmed]]
    const addressId = state.secondFactorEmailAddressId ?? state.emailAddressId
    if (strategy === 'email_code' && addressId !== undefined) {
      params.push(['email_address_id', addressId])
    }
    const body = formEncode(params)
    const res = await connectRequest('POST', url, this.headers(state.clientToken), body, undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      throw new Error(clerkError(res.raw, '两步验证码错误或已过期，请重新输入或重新发送', res.status))
    }
    return this.stateFrom(state.email, res.raw, state)
  }

  async fetchRelayJwt(sessionId: string, clientToken?: string, scope?: RequestScope): Promise<string> {
    if (!sessionId.trim()) {
      throw new Error('缺少有效的 Clerk 会话')
    }
    const url = this.nativeUrl('/v1/client/sessions/' + encodeURIComponent(sessionId.trim()) +
      '/tokens/' + encodeURIComponent(this.template))
    const res = await connectRequest('POST', url, this.headers(clientToken), '', undefined, scope)
    this.capture(url, res)
    if (res.status < 200 || res.status >= 300) {
      const code = clerkErrorCode(res.raw)
      const detail = code && /^[a-z0-9_]{1,48}$/.test(code) ? '（' + code + '）' : (res.status ? '（HTTP ' + res.status + '）' : '')
      throw new Error(clerkError(res.raw, '无法换取 Relay 访问令牌' + detail + '，请确认 Clerk JWT 模板 ' + this.template + ' 已启用',
        res.status))
    }
    const parsed = parseResponse(res.raw) as ClerkResponseEnvelope
    if (typeof parsed.jwt !== 'string' || !parsed.jwt.trim()) {
      throw new Error('Clerk 未返回有效的 JWT')
    }
    return parsed.jwt.trim()
  }
}
