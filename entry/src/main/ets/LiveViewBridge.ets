import { liveViewManager } from '@kit.LiveViewKit'
import { wantAgent } from '@kit.AbilityKit'
import type { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import type { WidgetSnapshot } from './WidgetSnapshot'

export interface LiveViewState {
  label: string
  color: string
  title: string
  threadId: string
}

export function buildLiveViewState(snapshot: WidgetSnapshot): LiveViewState | undefined {
  if (!snapshot.connected || snapshot.topStatus === 'offline') return undefined
  const pending = snapshot.pendingCount > 0
  if (!pending && snapshot.runningCount <= 0) return undefined
  return {
    label: pending ? '待处理 ' + snapshot.pendingCount : '运行中 ' + snapshot.runningCount,
    color: pending ? '#FF935400' : '#FF006B4B',
    title: snapshot.topTitle || 'T3 Code', threadId: snapshot.topThreadId
  }
}

export function supportsLiveView(): boolean {
  try {
    return canIUse('SystemCapability.LiveView.LiveViewService')
  } catch {
    return false
  }
}

const VIEW_ID = 310
let active: liveViewManager.LiveView | undefined
let restored = false
let stopRetryAfter = 0
let last = ''
let retryAfter = 0
let queue: Promise<void> = Promise.resolve()

async function rememberActive(context: common.Context, value: boolean): Promise<void> {
  try {
    const db = await preferences.getPreferences(context, 't3_live_view')
    await db.put('active', value)
    await db.flush()
  } catch {}
}

async function syncView(context: common.Context, state: LiveViewState | undefined): Promise<void> {
  try {
    if (!supportsLiveView()) return
    if (!restored) {
      restored = true
      try {
        const db = await preferences.getPreferences(context, 't3_live_view')
        if (await db.get('active', false) === true && await liveViewManager.isLiveViewEnabled()) {
          active = await liveViewManager.getActiveLiveView(VIEW_ID)
        }
      } catch (error) {
        // The system may have expired the view while the process was absent.
        if (error.code === 1003500009) await rememberActive(context, false)
      }
    }
    if (!state) {
      retryAfter = 0
      if (active && Date.now() >= stopRetryAfter) {
        stopRetryAfter = Date.now() + 60000
        const end: liveViewManager.LiveView = {
          id: VIEW_ID, event: 'PROGRESS', isMute: true,
          liveViewData: { primary: { title: 'T3 Code', keepTime: 0 } }
        }
        const stopped = await liveViewManager.stopLiveView(end)
        if (stopped.resultCode === 0) {
          active = undefined
          last = ''
          stopRetryAfter = 0
          await rememberActive(context, false)
        }
      }
      return
    }
    const key = JSON.stringify(state)
    stopRetryAfter = 0
    if (last === key || Date.now() < retryAfter) return
    retryAfter = Date.now() + 300000
    if (!await liveViewManager.isLiveViewEnabled()) return
    const tap = await wantAgent.getWantAgent({
      wants: [{ bundleName: 'com.lcw.t3companion', abilityName: 'EntryAbility',
        parameters: { threadId: state.threadId } }],
      operationType: wantAgent.OperationType.START_ABILITY, requestCode: VIEW_ID,
      wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    })
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT, status: 1,
      title: state.label, content: state.title, backgroundColor: state.color, isContentDisplayed: true
    }
    const view: liveViewManager.LiveView = {
      id: VIEW_ID, event: 'PROGRESS', isMute: true,
      liveViewData: {
        primary: { title: state.label, content: [{ text: state.title }], clickAction: tap, keepTime: 0 },
        capsule: capsule
      }
    }
    const result = active ? await liveViewManager.updateLiveView(view) : await liveViewManager.startLiveView(view)
    if (result.resultCode === 0) {
      const created = !active
      active = view
      last = key
      retryAfter = 0
      if (created) await rememberActive(context, true)
    }
  } catch {
    // Permission, service availability and system policy can change between calls.
  }
}

export function publishLiveView(snapshot: WidgetSnapshot, context: common.Context): Promise<void> {
  const state = buildLiveViewState(snapshot)
  queue = queue.then(() => syncView(context, state)).catch(() => {})
  return queue
}
