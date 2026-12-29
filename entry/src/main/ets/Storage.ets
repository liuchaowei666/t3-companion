import type { ConnectSettings } from './ClerkAuth'
import { publicSettings } from './ClerkAuth'
import { preferences } from '@kit.ArkData'
import type { common } from '@kit.AbilityKit'

import { normalizeHtu } from './Dpop'
import { secureOrigin } from './ConnectHttp'

import { loadSecret, removeSecret, saveSecret } from './SecureStore'

const STORE_NAME: string = 't3_prefs'
const KEY_HOST: string = 'host_origin'
const KEY_HOSTS: string = 'host_profiles'
const KEY_DRAFTS: string = 'thread_drafts'
export const DRAFT_LIMIT: number = 4096
const MAX_DRAFTS: number = 24

const DIRECT_ALIAS: string = 't3_direct_token'
const DIRECT_ORIGIN: string = 'saved_direct_origin'

export interface DirectSession {
  origin: string
  token: string
}

// Serialize the pair across page lifetimes, including disconnect during a save.
let directWrite: Promise<boolean> = Promise.resolve(true)

export function saveDirectSession(context: common.Context, origin: string, token: string): Promise<boolean> {
  directWrite = directWrite.then(async (): Promise<boolean> => {
    try {
      const safe = secureOrigin(origin)
      const pref = await preferences.getPreferences(context, STORE_NAME)
      // Invalidate the old destination before replacing its credential.
      await pref.put(DIRECT_ORIGIN, '')
      await pref.flush()
      await saveSecret(DIRECT_ALIAS, token)
      await pref.put(DIRECT_ORIGIN, safe)
      await pref.flush()
      return true
    } catch {
      return false
    }
  })
  return directWrite
}

export function clearDirectSession(context?: common.Context): Promise<boolean> {
  directWrite = directWrite.then(async (): Promise<boolean> => {
    let cleared = false
    try {
      if (context) {
        const pref = await preferences.getPreferences(context, STORE_NAME)
        await pref.put(DIRECT_ORIGIN, '')
        await pref.flush()
        cleared = true
      }
    } catch {
      // Still remove the asset if preferences are unavailable.
    }
    try {
      await removeSecret(DIRECT_ALIAS)
      return cleared
    } catch {
      return false
    }
  })
  return directWrite
}

export async function loadDirectSession(context: common.Context): Promise<DirectSession | undefined> {
  const pending = directWrite
  await pending
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    const value = await pref.get(DIRECT_ORIGIN, '')
    if (!value || typeof value !== 'string') {
      return undefined
    }
    const origin = secureOrigin(value)
    const token = await loadSecret(DIRECT_ALIAS)
    if (token && pending === directWrite) {
      return { origin: origin, token: token }
    }
  } catch {
    // Locked or unavailable storage must not invalidate a session.
  }
  return undefined
}

interface DraftEntry {
  scope: string
  id: string
  text: string
}

function boundedDraft(value: string): string {
  return value.slice(0, DRAFT_LIMIT).replace(/[\uD800-\uDBFF]$/, '')
}

async function draftEntries(pref: preferences.Preferences): Promise<DraftEntry[]> {
  let raw: preferences.ValueType
  try {
    raw = await pref.get(KEY_DRAFTS, '')
  } catch {
    throw new Error('读取草稿失败')
  }
  if (typeof raw !== 'string' || !raw) {
    return []
  }
  try {
    const entries = JSON.parse(raw) as DraftEntry[]
    return Array.isArray(entries) ? entries.filter((item: DraftEntry) =>
      typeof item?.scope === 'string' && typeof item.id === 'string' && typeof item.text === 'string' &&
      !!item.id && !!item.text && item.text.length <= DRAFT_LIMIT).slice(0, MAX_DRAFTS) : []
  } catch {
    return []
  }
}

// Serialize edits and removals, including a disconnect racing a pending flush.
let draftWrite: Promise<boolean> = Promise.resolve(true)

export async function loadDrafts(context: common.Context, scope: string): Promise<Map<string, string>> {
  const drafts = new Map<string, string>()
  await draftWrite
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    for (const item of await draftEntries(pref)) {
      if (item.scope === scope) {
        drafts.set(item.id, item.text)
      }
    }
  } catch {
    // An unavailable store must not prevent connection.
  }
  return drafts
}

// An empty id removes only this environment's drafts.
export function saveDraft(context: common.Context, scope: string, id: string, value: string): Promise<boolean> {
  draftWrite = draftWrite.then(async (): Promise<boolean> => {
    try {
      const pref = await preferences.getPreferences(context, STORE_NAME)
      const entries = (await draftEntries(pref)).filter((item: DraftEntry) =>
        item.scope !== scope || (!!id && item.id !== id))
      if (id && value) {
        entries.unshift({ scope: scope, id: id, text: boundedDraft(value) })
      }
      await pref.put(KEY_DRAFTS, JSON.stringify(entries.slice(0, MAX_DRAFTS)))
      await pref.flush()
      return true
    } catch {
      return false
    }
  })
  return draftWrite
}

export type ChatDensity = 'comfortable' | 'compact'
export type InboxSort = 'recent' | 'pending_first'

export interface UiPreferences {
  chatDensity: ChatDensity
  inboxSort: InboxSort
}

export async function loadUiPreferences(context: common.Context): Promise<UiPreferences> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    return {
      chatDensity: await pref.get('chatDensity', 'comfortable') === 'compact' ? 'compact' : 'comfortable',
      inboxSort: await pref.get('inboxSort', 'recent') === 'pending_first' ? 'pending_first' : 'recent'
    }
  } catch {
    return { chatDensity: 'comfortable', inboxSort: 'recent' }
  }
}

export async function saveUiPreferences(context: common.Context, ui: UiPreferences): Promise<boolean> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    await pref.put('chatDensity', ui.chatDensity === 'compact' ? 'compact' : 'comfortable')
    await pref.put('inboxSort', ui.inboxSort === 'pending_first' ? 'pending_first' : 'recent')
    await pref.flush()
    return true
  } catch {
    return false
  }
}

export interface HostProfile {
  label: string
  origin: string
  lastUsedAt: number
}

// Never spread a stored record or accept free-form labels. The host and
// optional port are the only display text required for a direct connection.
export function hostProfiles(items: HostProfile[]): HostProfile[] {
  if (!Array.isArray(items)) {
    return []
  }
  const byOrigin = new Map<string, HostProfile>()
  for (const item of items) {
    if (typeof item?.origin !== 'string' || !Number.isSafeInteger(item.lastUsedAt) || item.lastUsedAt < 0) {
      continue
    }
    try {
      const origin = secureOrigin(item.origin)
      const label = origin.substring('https://'.length)
      if (label.length > 259 || (byOrigin.get(origin)?.lastUsedAt ?? -1) >= item.lastUsedAt) {
        continue
      }
      byOrigin.set(origin, { label: label, origin: origin, lastUsedAt: item.lastUsedAt })
    } catch {
      // Drop malformed origins, including userinfo, paths, queries and fragments.
    }
  }
  return Array.from(byOrigin.values()).sort((a: HostProfile, b: HostProfile) => b.lastUsedAt - a.lastUsedAt).slice(0, 8)
}

export async function loadHostProfiles(context: common.Context): Promise<HostProfile[]> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    try {
      const raw = await pref.get(KEY_HOSTS, '')
      if (typeof raw === 'string' && raw) {
        return hostProfiles(JSON.parse(raw) as HostProfile[])
      }
    } catch {
      // Older installations only have the last successful origin.
    }
    const value = await pref.get(KEY_HOST, '')
    return typeof value === 'string' ? hostProfiles([{ label: '', origin: value, lastUsedAt: 0 }]) : []
  } catch {
    return []
  }
}

export async function saveHostProfiles(context: common.Context, items: HostProfile[]): Promise<boolean> {
  try {
    const safe = hostProfiles(items)
    const pref = await preferences.getPreferences(context, STORE_NAME)
    await pref.put(KEY_HOSTS, JSON.stringify(safe))
    await pref.put(KEY_HOST, safe[0]?.origin ?? '')
    await pref.flush()
    return true
  } catch {
    return false
  }
}

const KEY_ENVIRONMENTS: string = 'relay_environments'

export interface EnvironmentSummary {
  environmentId: string
  label: string
}

export interface SavedEnvironments {
  origin: string
  environments: EnvironmentSummary[]
}

// Rebuild each item on both read and write. Structural typing permits Relay
// records to contain endpoint URLs, timestamps and other unneeded fields.
export function environmentSnapshot(origin: string, items: EnvironmentSummary[]): SavedEnvironments {
  if (!/^https:\/\/[a-zA-Z0-9.-]+(:[0-9]{1,5})?$/.test(origin) || normalizeHtu(origin) !== origin + '/' ||
    !Array.isArray(items)) {
    throw new Error('Relay 环境记录无效')
  }
  const environments = items.map((item: EnvironmentSummary): EnvironmentSummary => {
    if (typeof item?.environmentId !== 'string' || !item.environmentId.trim() ||
      typeof item.label !== 'string' || !item.label.trim()) {
      throw new Error('Relay 环境记录无效')
    }
    return { environmentId: item.environmentId, label: item.label }
  })
  return { origin: origin, environments: environments }
}

export async function loadEnvironments(context: common.Context): Promise<SavedEnvironments | undefined> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    const raw = await pref.get(KEY_ENVIRONMENTS, '')
    if (typeof raw === 'string' && raw) {
      const saved = JSON.parse(raw) as SavedEnvironments
      return environmentSnapshot(saved.origin, saved.environments)
    }
  } catch {
    // Treat unavailable or invalid local data as an empty cache.
  }
  return undefined
}

export async function saveEnvironments(context: common.Context, snapshot: SavedEnvironments): Promise<boolean> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    const safe = environmentSnapshot(snapshot.origin, snapshot.environments)
    await pref.put(KEY_ENVIRONMENTS, JSON.stringify(safe))
    await pref.flush()
    return true
  } catch {
    return false
  }
}

const KEY_CONNECT: string = 'connect_public_config'

export async function loadConnectSettings(context: common.Context): Promise<ConnectSettings | undefined> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    const raw = await pref.get(KEY_CONNECT, '')
    if (typeof raw === 'string' && raw) {
      const parsed = JSON.parse(raw) as ConnectSettings
      if (typeof parsed?.relay !== 'string' || !parsed.relay.trim()) {
        return undefined
      }
      try {
        return publicSettings({ relay: parsed.relay, issuer: parsed.issuer ?? '', clientId: parsed.clientId ?? '' })
      } catch {
        // Email/password sign-in only needs the public Relay URL; OAuth fields
        // may still be empty and are validated again before browser sign-in.
        return { relay: secureOrigin(parsed.relay), issuer: '', clientId: '' }
      }
    }
  } catch {
    // Ignore invalid preferences.
  }
  return undefined
}

export async function saveConnectSettings(context: common.Context, config: ConnectSettings): Promise<boolean> {
  try {
    const pref = await preferences.getPreferences(context, STORE_NAME)
    await pref.put(KEY_CONNECT, JSON.stringify(publicSettings(config)))
    await pref.flush()
    return true
  } catch {
    return false
  }
}

// Persist only the validated public Relay origin while keeping any existing
// OAuth issuer/client ID fields intact.
export async function savePublicRelay(context: common.Context, relay: string): Promise<boolean> {
  try {
    const origin = secureOrigin(relay)
    const pref = await preferences.getPreferences(context, STORE_NAME)
    let issuer = ''
    let clientId = ''
    try {
      const raw = await pref.get(KEY_CONNECT, '')
      if (typeof raw === 'string' && raw) {
        const previous = JSON.parse(raw) as ConnectSettings
        if (typeof previous?.issuer === 'string' && typeof previous.clientId === 'string') {
          const valid = publicSettings({ relay: origin, issuer: previous.issuer, clientId: previous.clientId })
          issuer = valid.issuer
          clientId = valid.clientId
        }
      }
    } catch {
      // Previous OAuth fields were empty or invalid; keep only the Relay URL.
    }
    await pref.put(KEY_CONNECT, JSON.stringify({ relay: origin, issuer: issuer, clientId: clientId }))
    await pref.flush()
    return true
  } catch {
    return false
  }
}
