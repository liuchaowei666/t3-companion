import { huks } from '@kit.UniversalKeystoreKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { util, url } from '@kit.ArkTS'

const DEFAULT_KEY_ALIAS: string = 't3_connect_dpop_p256'
const BASE64_HELPER = new util.Base64Helper()
const TEXT_ENCODER = new util.TextEncoder()

export interface DpopPublicJwk {
  kty: string
  crv: string
  x: string
  y: string
}

export interface DpopProofInput {
  method: string
  url: string
  accessToken?: string
}

export function bytesToBase64Url(bytes: Uint8Array): string {
  const b64 = BASE64_HELPER.encodeToStringSync(bytes)
  return b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

function stringToBytes(value: string): Uint8Array {
  return TEXT_ENCODER.encodeInto(value)
}

function encodeJsonSegment(value: string): string {
  return bytesToBase64Url(stringToBytes(value))
}

export function normalizeHtu(rawUrl: string): string | null {
  try {
    const parsed = url.URL.parseURL(rawUrl.trim())
    if (parsed.protocol !== 'https:' || !parsed.hostname || parsed.username || parsed.password) {
      return null
    }
    return parsed.origin + (parsed.pathname || '/')
  } catch {
    return null
  }
}

export async function sha256Bytes(data: Uint8Array): Promise<Uint8Array> {
  try {
    // SDK 26 compares the entire @syscap tag including [since 12].
    // Guard the actual capability, then scope the false positive to each call.
    if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
      // @SuppressWarnings syscap
      const md = cryptoFramework.createMd('SHA256')
      // @SuppressWarnings syscap
      await md.update({ data: data })
      // @SuppressWarnings syscap
      const result = await md.digest()
      return result.data
    }
    throw new Error('设备不支持 SHA-256 摘要')
  } catch {
    throw new Error('SHA-256 计算失败')
  }
}

function parseSpkiP256Point(spki: Uint8Array): DpopPublicJwk {
  // X.509 SPKI for P-256 ends with uncompressed point: 0x04 || x (32) || y (32).
  if (spki.length < 65) {
    throw new Error('导出的 P-256 公钥长度异常')
  }
  const start = spki.length - 65
  if (spki[start] !== 0x04) {
    throw new Error('不支持的 P-256 公钥格式')
  }
  const x = spki.slice(start + 1, start + 33)
  const y = spki.slice(start + 33, start + 65)
  return {
    kty: 'EC',
    crv: 'P-256',
    x: bytesToBase64Url(x),
    y: bytesToBase64Url(y)
  }
}

function readAsn1Length(buf: Uint8Array, offset: number): number[] {
  const first = buf[offset]
  if ((first & 0x80) === 0) {
    return [first, offset + 1]
  }
  const count = first & 0x7f
  if (count === 0 || count > 2 || offset + 1 + count > buf.length) {
    throw new Error('ASN.1 长度字段无效')
  }
  let len = 0
  for (let i = 0; i < count; i++) {
    len = (len << 8) | buf[offset + 1 + i]
  }
  return [len, offset + 1 + count]
}

function padTo32Bytes(part: Uint8Array): Uint8Array {
  let start = 0
  while (start < part.length - 1 && part[start] === 0x00) {
    start++
  }
  const stripped = part.slice(start)
  if (stripped.length > 32) {
    throw new Error('ES256 签名分量超过 32 字节')
  }
  const out = new Uint8Array(32)
  out.set(stripped, 32 - stripped.length)
  return out
}

export function derToRawEs256(der: Uint8Array): Uint8Array {
  if (der.length === 64) {
    return der
  }
  if (der.length < 8 || der[0] !== 0x30) {
    throw new Error('ES256 签名 DER 格式无效')
  }
  const seqInfo = readAsn1Length(der, 1)
  let pos = seqInfo[1]
  if (pos + seqInfo[0] !== der.length) {
    throw new Error('ES256 签名长度无效')
  }
  if (der[pos] !== 0x02) {
    throw new Error('ES256 签名缺少 r 分量')
  }
  const rInfo = readAsn1Length(der, pos + 1)
  const rLen = rInfo[0]
  pos = rInfo[1]
  const rBytes = der.slice(pos, pos + rLen)
  pos += rLen

  if (der[pos] !== 0x02) {
    throw new Error('ES256 签名缺少 s 分量')
  }
  const sInfo = readAsn1Length(der, pos + 1)
  const sLen = sInfo[0]
  pos = sInfo[1]
  if (!rLen || !sLen || pos + sLen !== der.length) {
    throw new Error('ES256 签名分量长度无效')
  }
  const sBytes = der.slice(pos, pos + sLen)

  const raw = new Uint8Array(64)
  raw.set(padTo32Bytes(rBytes), 0)
  raw.set(padTo32Bytes(sBytes), 32)
  return raw
}

function keyOptions(generate: boolean): huks.HuksOptions {
  // Same versioned @syscap issue as MessageDigest above.
  if (canIUse('SystemCapability.Security.Huks.Core')) {
    // @SuppressWarnings syscap
    const sign = huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_SIGN
    // @SuppressWarnings syscap
    const properties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_ECC },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_ECC_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: generate ? sign | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_VERIFY : sign },
      { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA256 }
    ]
    return { properties: properties }
  }
  throw new Error('设备不支持 HUKS 密钥服务')
}

/**
 * Hardware-backed RFC 9449 DPoP signer using HarmonyOS HUKS (P-256 / ES256).
 * The private key stays inside HUKS and is never exported.
 */
export class HuksDpopSigner {
  private alias: string
  private cachedJwk?: DpopPublicJwk
  private cachedThumbprint?: string
  private loading?: Promise<DpopPublicJwk>

  constructor(alias: string = DEFAULT_KEY_ALIAS) {
    this.alias = alias
  }

  async ensureKey(): Promise<DpopPublicJwk> {
    if (this.cachedJwk) {
      return this.cachedJwk
    }
    if (!this.loading) {
      this.loading = this.loadKey().finally(() => {
        this.loading = undefined
      })
    }
    return this.loading
  }

  private async loadKey(): Promise<DpopPublicJwk> {
    try {
      const options = keyOptions(true)
      let exists = false
      try {
        exists = await huks.isKeyItemExist(this.alias, { properties: [] })
      } catch (checkErr) {
        const checkCode = (checkErr as Record<string, Object>)?.['code']
        if (checkCode === 12000011) {
          exists = false
        } else {
          throw checkErr as Error
        }
      }
      if (!exists) {
        await huks.generateKeyItem(this.alias, options)
      }
      const exported = await huks.exportKeyItem(this.alias, { properties: [] })
      if (!exported.outData) {
        throw new Error('未能导出 DPoP 公钥')
      }
      this.cachedJwk = parseSpkiP256Point(exported.outData)
      return this.cachedJwk
    } catch (e) {
      const code = (e as Record<string, Object>)?.['code']
      const suffix = typeof code === 'number' && Number.isFinite(code) ? '（错误码 ' + code + '）' : ''
      throw new Error('HUKS 初始化 DPoP 密钥失败' + suffix)
    }
  }

  async thumbprint(): Promise<string> {
    if (this.cachedThumbprint) {
      return this.cachedThumbprint
    }
    const jwk = await this.ensureKey()
    // RFC 7638 lexicographic member order: crv, kty, x, y
    const canonical = JSON.stringify({
      crv: jwk.crv,
      kty: jwk.kty,
      x: jwk.x,
      y: jwk.y
    })
    const digest = await sha256Bytes(stringToBytes(canonical))
    this.cachedThumbprint = bytesToBase64Url(digest)
    return this.cachedThumbprint
  }

  async createProof(input: DpopProofInput): Promise<string> {
    const htu = normalizeHtu(input.url)
    if (!htu) {
      throw new Error('DPoP 目标 URL 无效，必须为 HTTPS 地址')
    }
    const jwk = await this.ensureKey()
    const headerJson = JSON.stringify({
      typ: 'dpop+jwt',
      alg: 'ES256',
      jwk: jwk
    })
    const iat = Math.floor(Date.now() / 1000)
    const jti = util.generateRandomUUID()
    if (!jti?.trim()) {
      throw new Error('无法生成 DPoP 证明标识')
    }
    let payloadJson: string
    if (input.accessToken) {
      const ath = bytesToBase64Url(await sha256Bytes(stringToBytes(input.accessToken)))
      payloadJson = JSON.stringify({
        htm: input.method.toUpperCase(),
        htu: htu,
        jti: jti,
        iat: iat,
        ath: ath
      })
    } else {
      payloadJson = JSON.stringify({
        htm: input.method.toUpperCase(),
        htu: htu,
        jti: jti,
        iat: iat
      })
    }
    const headerSeg = encodeJsonSegment(headerJson)
    const payloadSeg = encodeJsonSegment(payloadJson)
    const signingInput = stringToBytes(headerSeg + '.' + payloadSeg)

    const rawSig = await this.signRaw(signingInput)
    return headerSeg + '.' + payloadSeg + '.' + bytesToBase64Url(rawSig)
  }

  private async signRaw(data: Uint8Array): Promise<Uint8Array> {
    try {
      const options = keyOptions(false)
      const initRes = await huks.initSession(this.alias, options)
      const handle = initRes.handle
      const finishOpts: huks.HuksOptions = {
        properties: options.properties,
        inData: data
      }
      const finishRes = await huks.finishSession(handle, finishOpts).catch(async () => {
        await huks.abortSession(handle, { properties: [] }).catch(() => {})
        throw new Error('签名未完成')
      })
      if (!finishRes.outData) {
        throw new Error('HUKS 未返回签名数据')
      }
      return derToRawEs256(finishRes.outData)
    } catch (e) {
      const code = (e as Record<string, Object>)?.['code']
      const suffix = typeof code === 'number' && Number.isFinite(code) ? '（错误码 ' + code + '）' : ''
      throw new Error('HUKS DPoP 签名失败' + suffix)
    }
  }
}
