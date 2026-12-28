import { CALLBACK } from './ClerkAuth'
import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { window } from '@kit.ArkUI'

const DOMAIN: number = 0x0000
const TAG: string = 'T3Companion'

export default class EntryAbility extends UIAbility {
  private stage?: window.WindowStage
  private ready: boolean = false
  private callbackUri: string = ''
  private threadId: string = ''

  private captureWant(want: Want): void {
    const raw = want.parameters?.['threadId']
    if (want.uri?.startsWith(CALLBACK + '?') && want.uri.length <= 8192) {
      this.callbackUri = want.uri
    } else if (typeof raw === 'string' && raw.trim() && raw.length <= 128) {
      this.threadId = raw.trim()
    }
    this.publishPending()
  }

  private publishPending(): void {
    if (!this.ready) {
      return
    }
    if (this.callbackUri) {
      AppStorage.setOrCreate('oauthCallbackUri', this.callbackUri)
      this.callbackUri = ''
    }
    if (this.threadId) {
      AppStorage.setOrCreate('pendingThreadId', this.threadId)
      this.threadId = ''
    }
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.captureWant(want)
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.captureWant(want)
  }

  onWindowStageDestroy(): void {
    this.ready = false
    this.stage = undefined
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.stage = stage
    this.ready = false
    try {
      stage.loadContent('pages/Index', (err) => {
        if (this.stage !== stage) {
          return
        }
        if (err && err.code) {
          hilog.error(DOMAIN, TAG, 'Failed to load content, code %{public}d', err.code)
          return
        }
        this.ready = true
        this.publishPending()
      })
    } catch {
      hilog.error(DOMAIN, TAG, 'Exception loading content')
    }
  }
}
