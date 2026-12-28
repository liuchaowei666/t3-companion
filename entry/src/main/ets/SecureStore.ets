import { asset } from '@kit.AssetStoreKit'
import { util } from '@kit.ArkTS'
import type { BusinessError } from '@kit.BasicServicesKit'

const TEXT_ENCODER = new util.TextEncoder()
const TEXT_DECODER = util.TextDecoder.create('utf-8')

function encode(value: string): Uint8Array {
  return TEXT_ENCODER.encodeInto(value)
}

function decode(bytes: Uint8Array): string {
  return TEXT_DECODER.decodeToString(bytes)
}

/**
 * Encrypted secret storage backed by HarmonyOS Asset Store Kit.
 * Intended for T3 Connect refresh/access tokens only.
 */
export async function saveSecret(alias: string, value: string): Promise<void> {
  const attr: asset.AssetMap = new Map()
  attr.set(asset.Tag.ALIAS, encode(alias))
  attr.set(asset.Tag.SECRET, encode(value))
  attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED)
  attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
  try {
    await asset.add(attr)
  } catch {
    throw new Error('无法保存安全凭据')
  }
}

export async function loadSecret(alias: string): Promise<string> {
  const query: asset.AssetMap = new Map()
  query.set(asset.Tag.ALIAS, encode(alias))
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
  try {
    const results = await asset.query(query)
    if (!results || results.length === 0) {
      return ''
    }
    const secret = results[0].get(asset.Tag.SECRET) as Uint8Array | undefined
    return secret ? decode(secret) : ''
  } catch (e) {
    if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) {
      throw new Error('无法读取安全凭据')
    }
    return ''
  }
}

export async function removeSecret(alias: string): Promise<void> {
  const query: asset.AssetMap = new Map()
  query.set(asset.Tag.ALIAS, encode(alias))
  try {
    await asset.remove(query)
  } catch (e) {
    if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) {
      throw new Error('无法删除安全凭据')
    }
  }
}
