import { preferences } from '@kit.ArkData'
import type { common } from '@kit.AbilityKit'
import { formBindingData, formProvider } from '@kit.FormKit'
import { buildWidgetSnapshot } from './WidgetSnapshot'
import type { WidgetSnapshot } from './WidgetSnapshot'

const SNAPSHOT = 't3_widget_snapshot'
const IDS = 't3_form_ids'

// Each file has a single writer. Reopen on cross-process reads to avoid stale XML caches.
function store(context: common.Context, name: string, refresh: boolean): preferences.Preferences {
  try {
    if (refresh) preferences.removePreferencesFromCacheSync(context, name)
    return preferences.getPreferencesSync(context, { name: name })
  } catch {
    throw new Error('Widget storage unavailable')
  }
}

export function trackForm(context: common.Context, id: string, add: boolean): void {
  if (!/^[0-9]{1,20}$/.test(id)) return
  try {
    const db = store(context, IDS, false)
    if (add) db.putSync(id, true)
    else db.deleteSync(id)
    db.flushSync()
  } catch {}
}

export function widgetBinding(context: common.Context): formBindingData.FormBindingData {
  try {
    const value = store(context, SNAPSHOT, true).getSync('snapshot', '')
    if (typeof value === 'string' && value) return formBindingData.createFormBindingData(value)
  } catch {}
  return formBindingData.createFormBindingData(buildWidgetSnapshot([], false))
}

export async function updateCard(id: string, data: formBindingData.FormBindingData): Promise<void> {
  try {
    await formProvider.updateForm(id, data)
  } catch {}
}

let previous = ''
let writes: Promise<void> = Promise.resolve()

export function publishWidgets(context: common.Context, snapshot: WidgetSnapshot): Promise<void> {
  const value = JSON.stringify(snapshot)
  if (previous === value) return writes
  previous = value
  writes = writes.then(async () => {
    if (previous !== value) return
    try {
      const db = await preferences.getPreferences(context, SNAPSHOT)
      await db.put('snapshot', value)
      await db.flush()
    } catch {
      if (previous === value) previous = ''
      return
    }
    if (previous !== value) return
    await preferences.removePreferencesFromCache(context, IDS)
    const registry = await preferences.getPreferences(context, IDS)
    const ids = Object.keys(await registry.getAll())
    await Promise.all(ids.map((id: string) => updateCard(id, formBindingData.createFormBindingData(value))))
  }).catch(() => {
    if (previous === value) previous = ''
  })
  return writes
}
