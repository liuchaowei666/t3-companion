import { ClerkAttempt, prepareLogin, launchLogin, finishLogin, publicSettings } from '../ClerkAuth'
import { pasteboard } from '@kit.BasicServicesKit'
import { RequestScope, secureOrigin, directHostOrigin } from '../ConnectHttp'
import { CLERK_SESSION_EXPIRED, ClerkFrontendClient, ClerkSignInState, DEFAULT_CLERK_FRONTEND_URL,
  DEFAULT_CLERK_JWT_TEMPLATE } from '../ClerkFrontendAuth'
import { EnvironmentSession } from '../EnvironmentSession'
import { notificationManager } from '@kit.NotificationKit'
import { pushService } from '@kit.PushKit'
import { common } from '@kit.AbilityKit'
import { DirectHttpError, Activity, Answer, emptyActivity, ModelSelection, modelChoices, ThreadSetting } from '../T3'
import { buildWidgetSnapshot } from '../WidgetSnapshot'
import { publishWidgets } from '../WidgetStore'
import { publishLiveView } from '../LiveViewBridge'
import { Client, Thread, Project, Shell, Inbox, groupThreads, isRunning, formatThreadStatus, subagentLabel, Approval, InputRequest } from '../T3'
import { LiveUpdates, LiveState } from '../LiveUpdates'
import { NetworkMonitor } from '../NetworkMonitor'
import { ChatTimeline } from '../ChatTimeline'
import { LoginView } from '../components/LoginView'
import { InboxNavigation, InboxView } from '../components/InboxView'
import { ChatView } from '../components/ChatView'
import { SettingsView } from '../components/SettingsView'
import { BG, SURFACE_WARN, TEXT_WARN } from '../components/Theme'
import { ConnectAuth } from '../ConnectAuth'
import { RelayClient, RelayConnectResponse, RelayEnvironmentRecord, RelayError } from '../Relay'
import { clearDirectSession, loadDirectSession, saveDirectSession } from '../Storage'
import { HostProfile, hostProfiles, loadHostProfiles, saveHostProfiles, environmentSnapshot, EnvironmentSummary, SavedEnvironments,
  ChatDensity, InboxSort, UiPreferences, loadUiPreferences, saveUiPreferences, loadDrafts, saveDraft,
  loadConnectSettings, saveConnectSettings, savePublicRelay, loadEnvironments, saveEnvironments } from '../Storage'
import { HuksDpopSigner } from '../Dpop'

const ROUTE_CHAT: string = 'chat'
const ROUTE_SETTINGS: string = 'settings'

@Entry
@Component
struct Index {
  private pathStack: NavPathStack = new NavPathStack()
  @State connectMode: boolean = false
  @State relayAddress: string = ''
  @State clerkSession: string = ''
  @State connectReady: boolean = false
  @State environmentId: string = ''
  private switchTarget: string = ''
  private switchOrigin: string = ''
  @State saved: SavedEnvironments | undefined = undefined
  @State issuer: string = ''
  @State clientId: string = ''
  @State clerkEmail: string = ''
  @State clerkCode: string = ''
  @State clerkPassword: string = ''
  @State clerkUsePassword: boolean = false
  @State clerkCodeSent: boolean = false
  @State clerkResendSeconds: number = 0
  @State clerkSecondStage: boolean = false
  @State clerkSecondFactorStrategy: string = ''
  @State clerkSecondFactorCode: string = ''
  @State clerkSecondFactorPrepared: boolean = false
  private clerkState?: ClerkSignInState
  private clerkClient?: ClerkFrontendClient
  private clerkFrontendSessionId: string = ''
  private clerkFrontendToken: string = ''
  private resendTimer: number = -1
  @State waiting: boolean = false
  @StorageLink('oauthCallbackUri') @Watch('onCallback') oauthCallbackUri: string = ''
  private attempt?: ClerkAttempt
  private verifiedSession: string = ''
  private relay?: RelayClient
  @State address: string = ''
  @State hosts: HostProfile[] = []
  @State restoringDirect: boolean = false
  @State retryOrigin: string = ''
  private directEdits: number = 0
  private localReady: Promise<void> = Promise.resolve()
  private hostWrite: Promise<boolean> = Promise.resolve(true)
  @State keyText: string = ''
  @State pushToken: string = ''
  @State pushInfo: string = ''
  @State pushBusy: boolean = false
  @State sessionExpired: boolean = false
  private threads: Thread[] = []
  private archived: Thread[] = []
  @State projects: Project[] = []
  @State inbox: Inbox = groupThreads([], '')
  @State filter: string = '全部'
  @State connection: LiveState = '轮询'
  @State reconnectCount: number = 0
  @State offline: boolean = false
  @State chatDensity: ChatDensity = 'comfortable'
  @State inboxSort: InboxSort = 'recent'
  private uiWrite: Promise<boolean> = Promise.resolve(true)
  private network: NetworkMonitor = new NetworkMonitor()
  @State current: Thread | undefined = undefined
  @State timeline: ChatTimeline = new ChatTimeline(() => this.current?.id, () => this.clock !== -1, () => this.visible)
  @State activity: Activity = emptyActivity()
  @State models: ModelSelection[] = []
  private seenRequests: Map<string, string> = new Map()
  private badgeWrite: Promise<void> = Promise.resolve()
  private badgeCount: number = -1
  @State approvals: Approval[] = []
  @State inputs: InputRequest[] = []
  @State hasOtherPending: boolean = false
  @State draft: string = ''
  @State unconfirmed: boolean = false
  @State query: string = ''
  @State error: string = ''
  @State busy: boolean = false
  @State sending: boolean = false
  @State reading: boolean = false
  @State listRefreshing: boolean = false
  @State chatRefreshing: boolean = false
  @StorageLink('pendingThreadId') @Watch('onPendingThreadChange') pendingThreadId: string = ''
  @State dpopThumbprint: string = ''
  @State dpopError: string = ''
  @State isConnected: boolean = false
  private api?: Client
  private live?: LiveUpdates
  private auth: ConnectAuth = new ConnectAuth()
  private visible: boolean = false
  private navigationReady: boolean = false
  private restoring: boolean = false
  private restoreVersion: number = 0
  private shellVersion: number = 0
  @State splitView: boolean = false
  private inboxNavigation?: InboxNavigation
  private loadingShell: boolean = false
  private connecting?: Client
  private loginRequests: RequestScope = new RequestScope()
  private updateTimer: number = -1
  private dirty: boolean = false
  private dpopSigner: HuksDpopSigner = new HuksDpopSigner()
  private clock: number = -1
  private epoch: number = 0
  private drafts: Map<string, string> = new Map()
  private draftScope: string = ''
  private draftTimer: number = -1

  private persistDraft(id: string, value: string): void {
    if (id === this.current?.id) {
      clearTimeout(this.draftTimer)
      this.draftTimer = -1
    }
    if (value) {
      this.drafts.set(id, value)
    } else {
      this.drafts.delete(id)
    }
    const context = this.hostContext()
    if (context && this.draftScope) {
      saveDraft(context, this.draftScope, id, value).then((saved: boolean) => {
        if (!saved && this.visible) {
          this.toast('草稿保存失败')
        }
      })
    }
  }

  private editDraft(value: string): void {
    this.draft = value
    clearTimeout(this.draftTimer)
    this.draftTimer = setTimeout(() => this.flushDraft(), 300)
  }

  private flushDraft(): void {
    if (this.current && (this.draftTimer !== -1 || this.draft !== (this.drafts.get(this.current.id) ?? ''))) {
      this.persistDraft(this.current.id, this.draft)
    }
  }

  private hostContext(): common.UIAbilityContext | undefined {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    } catch {
      return undefined
    }
  }

  private async restoreLocal(context: common.Context, version: number): Promise<void> {
    await this.uiWrite
    const ui = await loadUiPreferences(context)
    const hosts = await loadHostProfiles(context)
    if (version !== this.restoreVersion) {
      return
    }
    this.chatDensity = ui.chatDensity
    this.inboxSort = ui.inboxSort
    this.hosts = hosts
    if (this.directEdits === 0 && !this.address && !this.keyText && hosts.length) {
      this.address = hosts[0].origin
    }
  }

  private saveUi(): void {
    const context = this.hostContext()
    if (!context) {
      this.toast('未能保存显示偏好')
      return
    }
    const ui: UiPreferences = { chatDensity: this.chatDensity, inboxSort: this.inboxSort }
    this.uiWrite = this.uiWrite.then(() => saveUiPreferences(context, ui))
    this.uiWrite.then((ok: boolean) => {
      if (!ok && this.visible) {
        this.toast('未能保存显示偏好')
      }
    })
  }

  private toggleDensity(): void {
    this.chatDensity = this.chatDensity === 'compact' ? 'comfortable' : 'compact'
    this.saveUi()
  }

  private toggleSort(): void {
    this.inboxSort = this.inboxSort === 'recent' ? 'pending_first' : 'recent'
    this.updateInbox(this.threads)
    this.saveUi()
  }

  private updateHosts(items: HostProfile[]): void {
    const hosts = hostProfiles(items)
    this.hosts = hosts
    const context = this.hostContext()
    if (context) {
      // A quick remove after disconnect must win over the preceding save.
      this.hostWrite = this.hostWrite.then(() => saveHostProfiles(context, hosts))
      this.hostWrite.then((ok: boolean) => {
        if (!ok && this.visible) {
          this.toast('未能保存最近主机')
        }
      })
    }
  }

  private cancelDirectRestore(): void {
    this.directEdits++
    if (this.restoringDirect) {
      this.cancelWork()
    }
  }

  private selectHost(origin: string): void {
    this.cancelDirectRestore()
    if (this.address !== origin) {
      this.keyText = ''
      this.address = origin
    }
    this.error = ''
  }

  private removeHost(origin: string): void {
    this.updateHosts(this.hosts.filter((item: HostProfile) => item.origin !== origin))
    if (this.address === origin) {
      this.selectHost('')
    }
  }

  private async restoreConnect(): Promise<void> {
    if (this.restoring) {
      return
    }
    const context = this.hostContext()
    if (!context) {
      return
    }
    const epoch = this.epoch
    this.restoring = true
    const version = ++this.restoreVersion
    this.localReady = this.restoreLocal(context, version)
    await this.localReady
    const settings = await loadConnectSettings(context)
    const saved = await loadEnvironments(context)
    if (version !== this.restoreVersion || this.isConnected) {
      return
    }
    if (!this.relayAddress && !this.issuer && !this.clientId && !this.reading && !this.waiting) {
      this.saved = saved
      this.relayAddress = settings?.relay ?? saved?.origin ?? 'https://relay.t3.codes'
      this.issuer = settings?.issuer ?? ''
      this.clientId = settings?.clientId ?? ''
    }
    if (epoch === this.epoch && this.directEdits === 0 && !this.keyText && !this.connectMode && !this.reading) {
      await this.restoreDirect(context)
    }
  }

  private async restoreDirect(context: common.Context, retry: boolean = false): Promise<void> {
    const version = this.epoch
    const edits = this.directEdits
    const saved = await loadDirectSession(context)
    if (version !== this.epoch || this.isConnected || this.reading || this.connectMode || this.keyText ||
      edits !== this.directEdits) {
      return
    }
    if (!saved || (retry && saved.origin !== this.address)) {
      if (retry) {
        this.error = '无法读取上次连接，请重新输入令牌'
      }
      return
    }
    this.address = saved.origin
    this.retryOrigin = saved.origin
    this.restoringDirect = true
    await this.connect('', saved.token)
  }

  aboutToAppear(): void {
    this.inboxNavigation = new InboxNavigation(this.getUIContext())
  }

  onPageShow(): void {
    this.visible = true
    if (this.isConnected) {
      this.syncBadge(true)
    } else {
      this.publishInbox()
    }
    this.network.start((online: boolean) => this.networkChanged(online))
    this.restoreConnect()
    this.onCallback()
    this.startPolling()
    this.openPendingThreadIfReady()
    this.scheduleRefresh()
  }

  onPageHide(): void {
    this.flushDraft()
    this.visible = false
    this.network.stop()
    this.offline = false
    this.stopPolling()
    this.stopResendTimer()
    // submit already cancelled reads. Keep its socket, timeout and epoch alive
    // so a late acknowledgement can settle the draft even while hidden.
    if (!this.busy) {
      this.cancelWork()
    }
  }

  aboutToDisappear(): void {
    this.flushDraft()
    this.inboxNavigation?.dispose()
    this.visible = false
    this.network.stop()
    this.offline = false
    this.navigationReady = false
    this.restoreVersion++
    this.restoring = false
    this.stopPolling()
    this.stopResendTimer()
    this.cancelWork()
    this.resetConnect()
    this.api = undefined
  }

  private networkChanged(online: boolean): void {
    const offline = !online
    if (!this.visible || this.offline === offline) {
      return
    }
    this.offline = offline
    if (!this.isConnected) {
      return
    }
    if (this.offline) {
      this.publishInbox()
      this.stopPolling(true)
      // Preserve in-flight sends. Their completion refreshes the current route.
      if (!this.busy) {
        this.cancelReads()
      }
    } else {
      this.startPolling()
      this.scheduleRefresh(true)
    }
  }

  private cancelWork(): void {
    this.restoringDirect = false
    this.epoch++
    this.shellVersion++
    this.loadingShell = false
    this.loginRequests.cancel()
    this.loginRequests = new RequestScope()
    this.connecting?.cancelPending()
    this.connecting = undefined
    this.api?.cancelPending()
    // Opening the system browser hides this page. Keep its one-shot PKCE attempt.
    if (!this.isConnected && this.reading && !this.waiting) {
      this.resetConnect()
    }
    this.reading = false
    this.busy = false
    this.sending = false
    this.listRefreshing = false
    this.chatRefreshing = false
  }

  private scheduleRefresh(resuming: boolean = false): void {
    if (!this.api || this.clock === -1) {
      return
    }
    this.dirty = true
    if (this.updateTimer !== -1 || this.reading || this.busy) {
      return
    }
    const version = this.epoch
    this.updateTimer = setTimeout(() => {
      this.updateTimer = -1
      if (version !== this.epoch || !this.visible || this.offline || !this.dirty) {
        return
      }
      if (resuming) {
        this.live?.resume()
      }
      const stack = this.pathStack.getAllPathName()
      const top = stack[stack.length - 1]
      if (resuming || top === ROUTE_CHAT || !top) {
        this.refresh(false)
      }
    }, 300)
  }

  private startPolling(): void {
    if (this.clock !== -1) {
      this.stopPolling()
    }
    if (!this.visible || !this.isConnected || this.offline || this.sessionExpired) {
      return
    }
    this.clock = setInterval(() => {
      if (this.isConnected && !this.busy && !this.reading) {
        const stack = this.pathStack.getAllPathName()
        const top = stack.length > 0 ? stack[stack.length - 1] : ''
        if (top === ROUTE_CHAT || !top) {
          this.refresh(false)
          if (top === ROUTE_CHAT && (this.splitView || this.badgesSupported())) {
            this.refreshInbox(false)
          }
        }
      }
    }, 7000)
  }

  private stopPolling(keepCursor: boolean = false): void {
    this.stopUpdates(keepCursor)
    if (this.clock !== -1) {
      clearInterval(this.clock)
      this.clock = -1
    }
  }

  private stopUpdates(keepCursor: boolean = false): void {
    if (keepCursor) {
      this.live?.pause()
    } else {
      this.live?.stop()
    }
    this.timeline.cancelScroll()
    clearTimeout(this.updateTimer)
    this.updateTimer = -1
    this.dirty = false
  }

  private applyShell(shell: Shell): void {
    this.projects = shell.projects ?? []
    this.models = modelChoices(this.projects, shell.threads)
    this.archived = shell.archivedThreads ?? []
    this.updateInbox(shell.threads)
    this.syncBadge()
  }

  private badgesSupported(): boolean {
    try {
      return canIUse('SystemCapability.Notification.Notification')
    } catch {
      return false
    }
  }

  // Shell supplies one pending request per thread. Keep its ID across stale
  // snapshots so a new request on the same thread counts again.
  private syncBadge(force: boolean = false): void {
    const seen = new Map<string, string>()
    let count = 0
    for (const thread of this.threads) {
      if (thread.pendingRuntimeRequest) {
        const request = thread.pendingRuntimeRequest.id ?? ''
        if (this.current?.id === thread.id || this.seenRequests.get(thread.id) === request) {
          seen.set(thread.id, request)
        } else {
          count++
        }
      }
    }
    this.seenRequests = seen
    if (!force && this.badgeCount === count) {
      return
    }
    this.badgeCount = count
    this.badgeWrite = this.badgeWrite.then(async () => {
      try {
        if (count === this.badgeCount && this.badgesSupported()) {
          await notificationManager.setBadgeNumber(count)
        }
      } catch {
        if (this.badgeCount === count) {
          this.badgeCount = -1
        }
      }
    })
  }

  private publishInbox(): void {
    const snapshot = buildWidgetSnapshot(this.threads, this.isConnected && !this.offline && !this.sessionExpired)
    const context = this.hostContext()
    if (context) {
      publishWidgets(context, snapshot)
      publishLiveView(snapshot, context)
    }
  }

  private updateInbox(threads: Thread[]): void {
    const changed = threads !== this.threads
    this.threads = threads
    this.inbox = groupThreads(threads, this.query, this.inboxSort, this.archived)
    if (changed && this.isConnected) this.publishInbox()
  }

  private clearFilters(): void {
    this.query = ''
    this.filter = '全部'
    this.updateInbox(this.threads)
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message })
    } catch {
      // Ignore toast errors if context is tearing down.
    }
  }

  private openPendingThreadIfReady(): void {
    if (!this.visible || !this.navigationReady || !this.isConnected || !this.pendingThreadId || this.busy) {
      return
    }
    const targetId = this.pendingThreadId
    this.pendingThreadId = ''
    const matched = this.threads.find((t: Thread) => t.id === targetId) ??
      this.archived.find((t: Thread) => t.id === targetId)
    if (matched) {
      this.openThread(matched)
    } else {
      const placeholder: Thread = {
        id: targetId,
        title: '会话',
        updatedAt: new Date().toISOString(),
        status: 'idle'
      }
      this.openThread(placeholder)
    }
  }

  onPendingThreadChange(): void {
    this.openPendingThreadIfReady()
  }

  private async checkDpopKey(): Promise<void> {
    this.dpopError = ''
    try {
      this.dpopThumbprint = await this.dpopSigner.thumbprint()
    } catch (e) {
      this.dpopError = (e as Error).message || 'HUKS 密钥检查失败'
    }
  }

  private async signIn(): Promise<void> {
    const context = this.hostContext()
    if (!context || this.reading || this.waiting) {
      return
    }
    const version = ++this.epoch
    this.reading = true
    this.error = ''
    this.clerkSession = ''
    this.clearClerkFlow()
    try {
      const relayOrigin = this.requireRelayOrigin()
      const config = publicSettings({ relay: relayOrigin, issuer: this.issuer, clientId: this.clientId })
      if (!await saveConnectSettings(context, config)) {
        this.toast('未能保存公开配置')
      }
      if (version !== this.epoch) {
        return
      }
      const attempt = await prepareLogin(config, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      this.attempt = attempt
      this.waiting = true
      await launchLogin(context, attempt)
    } catch {
      if (version === this.epoch) {
        this.resetConnect()
        this.error = '无法开始登录，请检查 Relay、Clerk HTTPS 地址、公开 Client ID 和系统浏览器'
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  onCallback(): void {
    const uri = this.oauthCallbackUri
    if (!uri || !this.visible) {
      return
    }
    this.oauthCallbackUri = ''
    const pending = this.attempt
    if (!pending) {
      if (!this.isConnected && !this.reading && !this.connectReady) {
        this.keyText = ''
        this.connectMode = true
        this.error = '没有待完成的登录，请重新发起 Clerk 登录'
      }
      return
    }
    this.attempt = undefined
    this.waiting = false
    this.checkConnect(pending, uri)
  }

  private clerkClientFor(): ClerkFrontendClient {
    if (!this.clerkClient) {
      this.clerkClient = new ClerkFrontendClient(DEFAULT_CLERK_FRONTEND_URL, DEFAULT_CLERK_JWT_TEMPLATE)
    }
    return this.clerkClient
  }

  private stopResendTimer(reset: boolean = true): void {
    if (this.resendTimer !== -1) {
      clearInterval(this.resendTimer)
      this.resendTimer = -1
    }
    if (reset) {
      this.clerkResendSeconds = 0
    }
  }

  private startResendCountdown(): void {
    this.stopResendTimer(false)
    this.clerkResendSeconds = 60
    this.resendTimer = setInterval(() => {
      if (this.clerkResendSeconds <= 1) {
        this.stopResendTimer()
        return
      }
      this.clerkResendSeconds -= 1
    }, 1000)
  }

  private clearClerkSession(): void {
    if (this.clerkClient) {
      this.clerkClient.clearSession()
      this.clerkClient = undefined
    }
    this.clerkFrontendSessionId = ''
    this.clerkFrontendToken = ''
  }

  private clearClerkTransient(): void {
    this.clerkState = undefined
    this.clerkCodeSent = false
    this.clerkCode = ''
    this.clerkPassword = ''
    this.clerkSecondStage = false
    this.clerkSecondFactorStrategy = ''
    this.clerkSecondFactorCode = ''
    this.clerkSecondFactorPrepared = false
    this.stopResendTimer()
  }

  private clearClerkFlow(): void {
    this.clearClerkTransient()
    this.clearClerkSession()
  }

  private switchClerkMode(usePassword: boolean): void {
    if (this.reading || this.waiting) {
      return
    }
    this.clerkUsePassword = usePassword
    this.error = ''
    this.clearClerkFlow()
  }

  private resetConnect(): void {
    this.switchTarget = ''
    this.switchOrigin = ''
    this.attempt = undefined
    this.waiting = false
    this.verifiedSession = ''
    if (this.relay) {
      this.relay.resetTokenCache()
      this.relay = undefined
    } else {
      this.auth.resetTokenCache()
    }
    this.clearClerkFlow()
    this.clerkEmail = ''
    this.clerkSession = ''
    this.clerkUsePassword = false
    this.connectReady = false
    this.error = ''
  }

  private requireRelayOrigin(): string {
    const raw = this.relayAddress.trim()
    if (!raw) {
      throw new Error('请输入 Relay HTTPS 地址')
    }
    const candidate = /^[a-zA-Z0-9.-]+(:[0-9]{1,5})?\/?$/.test(raw)
      ? 'https://' + raw.replace(/\/$/, '')
      : raw
    try {
      const origin = secureOrigin(candidate)
      this.relayAddress = origin
      return origin
    } catch {
      throw new Error('请输入有效的 Relay HTTPS 地址，例如 https://relay.example.com')
    }
  }

  private async fetchFreshClerkJwt(): Promise<string> {
    if (!this.clerkFrontendSessionId) {
      throw new Error(CLERK_SESSION_EXPIRED)
    }
    const client = this.clerkClientFor()
    return await client.fetchRelayJwt(this.clerkFrontendSessionId, this.clerkFrontendToken)
  }

  private enterSecondFactor(state: ClerkSignInState): void {
    this.clerkState = state
    this.clerkSecondStage = true
    const factors = state.secondFactors ?? []
    let strategy = ''
    if (factors.indexOf('totp') >= 0) {
      strategy = 'totp'
    } else if (factors.indexOf('email_code') >= 0) {
      strategy = 'email_code'
    } else if (factors.indexOf('phone_code') >= 0) {
      strategy = 'phone_code'
    }
    this.clerkSecondFactorStrategy = strategy
    this.clerkSecondFactorCode = ''
    this.clerkSecondFactorPrepared = strategy === 'totp'
    this.clerkCode = ''
    this.clerkPassword = ''
    this.stopResendTimer()
    this.error = strategy ? '' : '此账号的两步验证方式暂不支持，请展开高级选项改用浏览器登录'
  }

  private async sendSecondFactorCode(): Promise<void> {
    if (this.reading || this.waiting || !this.clerkSecondStage) {
      return
    }
    const strategy = this.clerkSecondFactorStrategy
    if (strategy !== 'email_code' && strategy !== 'phone_code') {
      return
    }
    if (this.clerkSecondFactorPrepared && this.clerkResendSeconds > 0) {
      this.error = '验证码已发送，请 ' + this.clerkResendSeconds + ' 秒后再重新发送'
      return
    }
    const state = this.clerkState
    if (!state) {
      this.error = '登录状态无效，请重新开始'
      return
    }
    const version = ++this.epoch
    this.reading = true
    this.error = ''
    try {
      const client = this.clerkClientFor()
      const prepared = await client.prepareSecondFactor(state, strategy, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      this.clerkState = prepared
      this.clerkSecondFactorPrepared = true
      this.startResendCountdown()
    } catch (e) {
      if (version === this.epoch) {
        this.error = e instanceof Error ? e.message : '发送两步验证码失败，请稍后重试'
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  private async verifySecondFactorCode(): Promise<void> {
    if (this.reading || this.waiting) {
      return
    }
    const state = this.clerkState
    const strategy = this.clerkSecondFactorStrategy
    if (!state || !this.clerkSecondStage || !strategy) {
      if (this.clerkSecondStage) {
        this.error = '此账号的两步验证方式暂不支持，请展开高级选项改用浏览器登录'
      }
      return
    }
    if (!this.clerkSecondFactorPrepared) {
      this.error = strategy === 'totp' ? '请输入身份验证器验证码' : '请先发送两步验证码'
      return
    }
    const code = this.clerkSecondFactorCode.trim()
    if (strategy === 'totp' ? !/^[0-9]{6}$/.test(code) : !/^[0-9]{4,10}$/.test(code)) {
      this.error = strategy === 'totp' ? '请输入 6 位身份验证器验证码' : '请输入正确的两步验证码'
      return
    }
    const version = ++this.epoch
    this.reading = true
    this.error = ''
    try {
      const client = this.clerkClientFor()
      const verified = await client.verifySecondFactor(state, strategy, code, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      if (verified.requiresSecondFactor || (verified.status && verified.status !== 'complete') ||
        !verified.sessionId) {
        throw new Error('两步验证尚未完成，请重试或使用高级选项中的浏览器登录')
      }
      this.clerkState = verified
      this.clerkFrontendSessionId = verified.sessionId
      this.clerkFrontendToken = verified.clientToken ?? ''
      const token = await client.fetchRelayJwt(verified.sessionId, verified.clientToken, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      this.clerkCode = ''
      this.clerkPassword = ''
      this.clerkSecondFactorCode = ''
      await this.checkConnect(undefined, '', token)
    } catch (e) {
      if (version === this.epoch) {
        this.clerkSecondFactorCode = ''
        this.error = e instanceof Error ? e.message : '两步验证失败，请稍后重试'
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  private async sendClerkCode(): Promise<void> {
    if (this.reading || this.waiting) {
      return
    }
    if (this.clerkCodeSent && this.clerkResendSeconds > 0) {
      this.error = '验证码已发送，请 ' + this.clerkResendSeconds + ' 秒后再重新发送'
      return
    }
    const email = this.clerkEmail.trim()
    if (!email || !email.includes('@')) {
      this.error = '请输入有效的邮箱地址'
      return
    }
    const version = ++this.epoch
    this.error = ''
    this.clerkCode = ''
    this.clerkPassword = ''
    try {
      this.requireRelayOrigin()
    } catch (e) {
      this.error = e instanceof Error ? e.message : '请输入有效的 Relay HTTPS 地址'
      return
    }
    this.reading = true
    try {
      const client = this.clerkClientFor()
      let active: ClerkSignInState
      const existing = this.clerkState
      if (!existing || existing.email !== email || !existing.signInId || !this.clerkCodeSent) {
        active = await client.startSignIn(email, this.loginRequests)
        if (version !== this.epoch) {
          return
        }
        if (!active.supportsEmailCode) {
          throw new Error('该账号未启用邮箱验证码登录，请改用密码登录')
        }
        this.clerkState = active
      } else {
        if (!existing.supportsEmailCode) {
          throw new Error('该账号未启用邮箱验证码登录，请改用密码登录')
        }
        active = existing
      }
      const sent = await client.sendEmailCode(active, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      this.clerkState = sent
      this.clerkCodeSent = true
      this.clerkUsePassword = false
      this.clerkCode = ''
      this.startResendCountdown()
    } catch (e) {
      if (version === this.epoch) {
        this.clearClerkFlow()
        this.error = e instanceof Error ? e.message : '发送验证码失败，请稍后重试'
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  private async loginWithClerk(): Promise<void> {
    if (this.reading || this.waiting) {
      return
    }
    if (this.clerkSecondStage) {
      return this.verifySecondFactorCode()
    }
    const email = this.clerkEmail.trim()
    if (!email || !email.includes('@')) {
      this.error = '请输入有效的邮箱地址'
      return
    }
    try {
      this.requireRelayOrigin()
    } catch (e) {
      this.error = e instanceof Error ? e.message : '请输入有效的 Relay HTTPS 地址'
      return
    }
    const usePassword = this.clerkUsePassword
    if (usePassword) {
      if (!this.clerkPassword) {
        this.error = '请输入密码'
        return
      }
    } else {
      if (!this.clerkState || !this.clerkCodeSent) {
        this.error = '请先发送邮箱验证码'
        return
      }
      if (!/^[0-9]{4,10}$/.test(this.clerkCode.trim())) {
        this.error = '请输入正确的邮箱验证码'
        return
      }
    }
    const version = ++this.epoch
    this.reading = true
    this.error = ''
    try {
      const client = this.clerkClientFor()
      let state = this.clerkState
      if (!state || state.email !== email || !state.signInId) {
        if (!usePassword) {
          throw new Error('请先发送邮箱验证码')
        }
        state = await client.startSignIn(email, this.loginRequests)
        if (version !== this.epoch) {
          return
        }
        this.clerkState = state
      }
      if (usePassword && !state.supportsPassword) {
        throw new Error('该账号未启用密码登录，请改用邮箱验证码登录')
      }
      if (!usePassword && !state.supportsEmailCode) {
        throw new Error('该账号未启用邮箱验证码登录，请改用密码登录')
      }
      let verified: ClerkSignInState
      if (state.status === 'complete' && state.sessionId) {
        verified = state
      } else {
        verified = usePassword
          ? await client.verifyPassword(state, this.clerkPassword, this.loginRequests)
          : await client.verifyEmailCode(state, this.clerkCode, this.loginRequests)
      }
      if (version !== this.epoch) {
        return
      }
      if (verified.requiresSecondFactor) {
        this.enterSecondFactor(verified)
        if (this.clerkSecondFactorPrepared || !this.clerkSecondFactorStrategy) {
          return
        }
        try {
          const prepared = await client.prepareSecondFactor(verified, this.clerkSecondFactorStrategy,
            this.loginRequests)
          if (version !== this.epoch) {
            return
          }
          this.clerkState = prepared
          this.clerkSecondFactorPrepared = true
          this.error = ''
          this.startResendCountdown()
        } catch (e) {
          if (version === this.epoch) {
            this.error = e instanceof Error ? e.message : '发送两步验证码失败，请稍后重试'
          }
        }
        return
      }
      if (!verified.sessionId || (verified.status && verified.status !== 'complete')) {
        throw new Error('登录尚未完成，请重试或使用高级选项中的浏览器登录')
      }
      this.clerkState = verified
      this.clerkFrontendSessionId = verified.sessionId
      this.clerkFrontendToken = verified.clientToken ?? ''
      const token = await client.fetchRelayJwt(verified.sessionId, verified.clientToken, this.loginRequests)
      if (version !== this.epoch) {
        return
      }
      this.clerkCode = ''
      this.clerkPassword = ''
      await this.checkConnect(undefined, '', token)
    } catch (e) {
      if (version === this.epoch) {
        this.clerkCode = ''
        this.clerkPassword = ''
        this.error = e instanceof Error ? e.message : '登录失败，请稍后重试'
        this.toast(this.error)
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  private async checkConnect(pending?: ClerkAttempt, uri: string = '', token: string = ''): Promise<void> {
    if (!token && !pending && (this.reading || !this.clerkSession || !this.relayAddress)) {
      return
    }
    const version = ++this.epoch
    this.error = ''
    this.reading = true
    try {
      const relayUrl = this.requireRelayOrigin()
      let session = token ? token : (pending ? await finishLogin(pending, uri, this.loginRequests) : this.clerkSession.trim())
      if (version !== this.epoch) {
        return
      }
      const relay = new RelayClient(relayUrl, this.dpopSigner, this.auth)
      this.relay = relay
      let rows: RelayEnvironmentRecord[]
      try {
        rows = await relay.checkReadiness(session)
      } catch (e) {
        if (!(e instanceof RelayError) || e.status !== 401) {
          throw e as Error
        }
        if (!token || !this.clerkFrontendSessionId) {
          throw e as Error
        }
        let refreshed = ''
        try {
          refreshed = await this.fetchFreshClerkJwt()
        } catch {
          throw new Error(CLERK_SESSION_EXPIRED)
        }
        if (version !== this.epoch) {
          return
        }
        session = refreshed
        try {
          rows = await relay.checkReadiness(session)
        } catch (retryErr) {
          if (retryErr instanceof RelayError && retryErr.status === 401) {
            throw new Error('Relay 未接受此 Clerk 授权，请确认 Clerk 已启用 t3-relay JWT 模板')
          }
          throw retryErr as Error
        }
      }
      if (version !== this.epoch) {
        return
      }
      this.clerkSession = ''
      this.clerkEmail = ''
      this.clerkUsePassword = false
      this.clearClerkTransient()
      if (!token) {
        this.clearClerkSession()
      }
      this.verifiedSession = session
      this.connectReady = true
      this.relayAddress = relay.origin()
      const snapshot = environmentSnapshot(relay.origin(), rows)
      this.saved = snapshot
      const context = this.hostContext()
      if (!context) {
        if (version === this.epoch) {
          this.error = '本次环境列表未能保存到设备'
        }
      } else {
        const savedEnvironments = await saveEnvironments(context, snapshot)
        const savedRelay = await savePublicRelay(context, relay.origin())
        if (version === this.epoch) {
          if (!savedEnvironments) {
            this.error = '本次环境列表未能保存到设备'
          } else if (!savedRelay) {
            this.error = 'Relay 地址未能保存到设备'
          }
        }
      }
      if (version === this.epoch && this.switchTarget) {
        const target = this.switchTarget
        const origin = this.switchOrigin
        this.switchTarget = ''
        this.switchOrigin = ''
        if (snapshot.origin === origin && snapshot.environments.some((env: EnvironmentSummary) =>
          env.environmentId === target)) {
          this.reading = false
          await this.connect(target)
        } else {
          this.error = '所选环境不可用，请从最新列表选择'
        }
      }
    } catch (e) {
      if (version === this.epoch) {
        const savedEmail = this.clerkEmail
        const savedRelay = this.relayAddress
        this.resetConnect()
        this.clerkEmail = savedEmail
        this.relayAddress = savedRelay
        if ((pending || token) && e instanceof RelayError && e.status === 401) {
          this.error = token
            ? 'Relay 未接受此 Clerk 授权，请确认 Clerk 已启用 t3-relay JWT 模板'
            : 'Relay 未接受此 Clerk 授权，请使用符合 Relay JWT 模板的会话令牌'
        } else {
          this.error = e instanceof Error ? e.message : '验证失败，请检查 Clerk 和 Relay 配置'
        }
        this.toast(this.error)
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
      }
    }
  }

  private async environmentClient(id: string, version: number): Promise<Client> {
    const relay = this.relay
    if (!relay || !this.connectReady || !this.verifiedSession) {
      throw new Error('请重新验证 Clerk 会话')
    }
    let linked: RelayConnectResponse
    try {
      linked = await relay.connectWithSession(id, this.verifiedSession)
    } catch (e) {
      if (!(e instanceof RelayError) || e.status !== 401) {
        throw e as Error
      }
      if (!this.clerkFrontendSessionId) {
        throw new Error(CLERK_SESSION_EXPIRED)
      }
      let refreshed = ''
      try {
        refreshed = await this.fetchFreshClerkJwt()
      } catch {
        throw new Error(CLERK_SESSION_EXPIRED)
      }
      if (version !== this.epoch) {
        throw new Error('已断开连接')
      }
      this.verifiedSession = refreshed
      try {
        linked = await relay.connectWithSession(id, refreshed)
      } catch (retryErr) {
        if (retryErr instanceof RelayError && retryErr.status === 401) {
          throw new Error(CLERK_SESSION_EXPIRED)
        }
        throw retryErr as Error
      }
    }
    if (version !== this.epoch) {
      throw new Error('已断开连接')
    }
    const session = await EnvironmentSession.open(id, linked, relay.getSigner(), this.loginRequests)
    const client = new Client(session)
    session.onExpired = () => {
      if (this.api === client && !this.sessionExpired) {
        this.sessionExpired = true
        this.publishInbox()
        this.stopPolling()
        this.error = ''
      }
    }
    return client
  }

  private environmentLabel(): string {
    return this.saved?.environments.find((env: EnvironmentSummary) =>
      env.environmentId === this.environmentId)?.label ?? this.environmentId
  }

  private switchEnvironment(id: string): void {
    const saved = this.saved
    if (!this.isConnected || this.busy || this.pushBusy || !saved || !id || this.environmentId === id ||
      !saved.environments.some((env: EnvironmentSummary) => env.environmentId === id)) {
      return
    }
    // The previous connection already released Clerk and Relay credentials.
    this.disconnect(false)
    this.pendingThreadId = ''
    this.connectMode = true
    this.switchTarget = id
    this.switchOrigin = saved.origin
    this.toast('请重新登录以切换环境')
  }

  private reconnectEnvironment(): void {
    if (!this.sessionExpired || this.busy) {
      return
    }
    // Drop the expired credentials, retaining the public Connect configuration
    // and saved environment labels for the next authentication.
    this.disconnect(false)
    this.connectMode = true
  }

  private async connect(environmentId: string = '', restoredToken: string = ''): Promise<void> {
    if (!restoredToken) {
      this.cancelDirectRestore()
    }
    if (this.reading) {
      return
    }
    this.error = ''
    this.reading = true
    const version = ++this.epoch
    const directToken = restoredToken || this.keyText.trim()
    try {
      if (!environmentId) {
        this.address = directHostOrigin(this.address)
      }
      const client = environmentId ? await this.environmentClient(environmentId, version) :
        new Client(this.address, directToken)
      if (version !== this.epoch) {
        return
      }
      this.connecting = client
      const shell = await client.list()
      await this.localReady
      const context = this.hostContext()
      const scope = JSON.stringify([client.getOrigin(), environmentId, shell.eventLogId ?? ''])
      const drafts = context ? await loadDrafts(context, scope) : new Map<string, string>()
      if (version !== this.epoch) {
        return
      }
      this.api = client
      this.environmentId = environmentId
      this.draftScope = scope
      this.drafts = drafts
      this.applyShell(shell)
      this.live = client.updates(() => this.scheduleRefresh(), (state: LiveState, retries: number) => {
        this.connection = state
        this.reconnectCount = retries
      })
      this.keyText = ''
      this.isConnected = true
      this.publishInbox()
      this.startPolling()
      if (environmentId) {
        this.resetConnect()
      } else {
        this.address = client.getOrigin()
        this.retryOrigin = ''
        if (context && !restoredToken && directToken) {
          saveDirectSession(context, this.address, directToken).then((ok: boolean) => {
            if (!ok && version === this.epoch) {
              this.toast('无法保存直连凭据，下次请重新连接')
            }
          })
        }
        const recent: HostProfile = { label: '', origin: this.address, lastUsedAt: Date.now() }
        this.updateHosts([recent, ...this.hosts])
      }
      if (this.clock !== -1) {
        this.live.watch(shell)
      }
    } catch (e) {
      if (version === this.epoch) {
        if (restoredToken && e instanceof DirectHttpError && (e.status === 401 || e.status === 403)) {
          this.retryOrigin = ''
          this.error = '上次连接已失效，请重新连接'
          await this.clearCredentials()
          return
        }
        this.error = '连接失败 · ' + ((e as Error).message || '检查网络与令牌')
      }
    } finally {
      if (version === this.epoch) {
        this.connecting = undefined
        this.restoringDirect = false
        this.reading = false
        this.openPendingThreadIfReady()
      }
    }
  }

  private async clearCredentials(): Promise<void> {
    if (!await clearDirectSession(this.hostContext()) && this.visible) {
      this.toast('未能完全清除直连凭据')
    }
  }

  private disconnect(explicit: boolean = true): void {
    if (explicit) {
      this.retryOrigin = ''
      this.clearCredentials()
      const context = this.hostContext()
      if (context && this.draftScope) {
        saveDraft(context, this.draftScope, '', '').then((saved: boolean) => {
          if (!saved) {
            this.toast('未能清除本机草稿')
          }
        })
      }
    } else {
      this.flushDraft()
    }
    clearTimeout(this.draftTimer)
    this.draftTimer = -1
    this.draftScope = ''
    this.navigationReady = false
    this.stopPolling()
    this.cancelWork()
    this.live = undefined
    this.connection = '轮询'
    this.reconnectCount = 0
    this.resetConnect()
    this.api = undefined
    this.isConnected = false
    this.current = undefined
    this.filter = '全部'
    this.projects = []
    this.archived = []
    this.updateInbox([])
    this.publishInbox()
    this.models = []
    this.environmentId = ''
    this.syncBadge(true)
    this.timeline.clearHistory()
    this.activity = emptyActivity()
    this.approvals = []
    this.inputs = []
    this.hasOtherPending = false
    this.drafts.clear()
    this.draft = ''
    this.unconfirmed = false
    this.sessionExpired = false
    this.query = ''
    this.pushToken = ''
    this.pushInfo = ''
    this.pushBusy = false
    this.error = ''
    this.pathStack.clear()
  }

  private async refreshInbox(manual: boolean = true): Promise<void> {
    if (this.offline || this.sessionExpired || this.busy) {
      this.listRefreshing = false
      return
    }
    if (!this.current) {
      await this.refresh(true)
      return
    }
    // In split mode a list refresh must not replace the open thread subscription.
    const api = this.api
    if (!this.visible || !api || this.loadingShell) {
      return
    }
    this.loadingShell = true
    const version = ++this.shellVersion
    this.listRefreshing = manual
    try {
      const shell = await api.list()
      if (version === this.shellVersion && this.visible && this.api === api && this.current) {
        this.applyShell(shell)
      }
    } catch {
      if (manual && version === this.shellVersion && this.visible && this.api === api && !this.sessionExpired) {
        this.toast('会话列表刷新失败')
      }
    } finally {
      if (version === this.shellVersion) {
        this.loadingShell = false
        this.listRefreshing = false
      }
    }
  }

  private async refresh(manual: boolean = true): Promise<void> {
    if (this.offline || this.sessionExpired) {
      this.chatRefreshing = false
      this.listRefreshing = false
      return
    }
    if (!this.visible || this.reading || !this.api || this.busy) {
      return
    }
    clearTimeout(this.updateTimer)
    this.updateTimer = -1
    this.dirty = false
    const version = ++this.epoch
    this.reading = true
    if (manual) {
      if (this.current) {
        this.chatRefreshing = true
      } else {
        this.listRefreshing = true
      }
    }
    try {
      const api = this.api
      if (this.current) {
        const previousPending = this.tailCount()
        const id = this.current.id
        const data = await api.detail(id)
        if (version !== this.epoch || this.current?.id !== id || !this.visible || this.api !== api) {
          return
        }
        if (this.clock !== -1) {
          this.live?.watch(data, id)
        }
        const row = this.threads.find((t: Thread) => t.id === id) ?? this.archived.find((t: Thread) => t.id === id)
        const previous = row ?? this.current
        const updated: Thread = {
          id: id, title: data.title?.trim() || previous.title, status: data.status || previous.status,
          activeRunId: data.activeRunId, updatedAt: previous.updatedAt, pendingRuntimeRequest: previous.pendingRuntimeRequest,
          projectId: previous.projectId, createdBy: previous.createdBy, runningSubagentCount: previous.runningSubagentCount,
          blockedOnThreadWait: previous.blockedOnThreadWait, modelSelection: data.modelSelection ?? previous.modelSelection,
          runtimeMode: data.runtimeMode ?? previous.runtimeMode, interactionMode: data.interactionMode ?? previous.interactionMode,
          settledAt: previous.settledAt, settledOverride: previous.settledOverride, latestRunId: previous.latestRunId
        }
        this.current = updated
        if (row && (row.title !== updated.title || row.status !== updated.status ||
          row.activeRunId !== updated.activeRunId || row.runtimeMode !== updated.runtimeMode ||
          row.interactionMode !== updated.interactionMode ||
          JSON.stringify(row.modelSelection) !== JSON.stringify(updated.modelSelection))) {
          this.archived = this.archived.map((t: Thread) => t.id === id ? updated : t)
          this.updateInbox(this.threads.map((t: Thread) => t.id === id ? updated : t))
        }
        const confirmed = api.reconcile(id, data.messages)
        this.unconfirmed = !!api.unconfirmedText(id)
        if (confirmed && confirmed === this.draft.trim()) {
          this.draft = ''
          this.persistDraft(id, '')
          this.error = ''
        }
        this.approvals = data.approvals
        this.inputs = data.inputs
        this.hasOtherPending = data.hasPendingOtherRequest
        this.activity = data.activity ?? emptyActivity()
        this.timeline.update(data.messages, previousPending, this.tailCount(), manual)
      } else {
        const shell = await api.list()
        if (version !== this.epoch) {
          return
        }
        this.applyShell(shell)
        if (this.clock !== -1) {
          this.live?.watch(shell)
        }
      }
      if (this.error.startsWith('同步失败')) {
        this.error = ''
      }
    } catch (e) {
      if (version === this.epoch && !this.sessionExpired) {
        this.error = '同步失败 · ' + ((e as Error).message || '检查网络与令牌')
      }
    } finally {
      if (version === this.epoch) {
        this.reading = false
        if (!this.loadingShell) {
          this.listRefreshing = false
        }
        this.chatRefreshing = false
        if (this.dirty) {
          this.scheduleRefresh()
        }
      }
    }
  }

  private tailCount(): number {
    return this.approvals.length + this.inputs.length + Number(!!this.activity.recent.length) +
      Number(!!this.activity.failure) + Number(!!this.activity.secrets)
  }

  private cancelReads(): void {
    this.epoch++
    this.shellVersion++
    this.api?.cancelReads()
    this.loadingShell = false
    this.reading = false
    this.listRefreshing = false
    this.chatRefreshing = false
  }

  private async createThread(projectId: string, first: string): Promise<boolean> {
    const api = this.api
    const project = this.projects.find((p: Project) => p.id === projectId)
    if (!api || !project || !this.visible || this.busy || this.offline || this.sessionExpired) {
      return false
    }
    const recent = this.threads.concat(this.archived).find((t: Thread) =>
      t.projectId === projectId && t.createdBy === 'user' && !!t.modelSelection)
    this.busy = true
    this.error = ''
    this.cancelReads()
    const version = this.epoch
    let created: Thread
    try {
      const title = first.trim().split('\n')[0].slice(0, 64).replace(/[\uD800-\uDBFF]$/, '')
      created = await api.createThread(project, title, recent?.modelSelection)
    } catch (e) {
      if (version === this.epoch) {
        this.error = (e as Error).message
      }
      return false
    } finally {
      if (version === this.epoch) {
        this.busy = false
      }
    }
    if (version !== this.epoch || api !== this.api) {
      return false
    }
    this.threads = [created, ...this.threads]
    this.publishInbox()
    this.clearFilters()
    if (first.trim()) {
      this.persistDraft(created.id, first)
    }
    if (!this.visible || !this.navigationReady) {
      this.pendingThreadId = created.id
    } else {
      this.openThread(created)
      if (first.trim()) {
        await this.submit()
      }
    }
    return true
  }

  private async changeSetting(id: string, setting: ThreadSetting): Promise<void> {
    const api = this.api
    if (!api || !this.visible || this.current?.id !== id || this.busy || this.offline || this.sessionExpired) {
      return
    }
    this.busy = true
    this.error = ''
    this.cancelReads()
    const version = this.epoch
    try {
      await api.setThreadSetting(id, setting)
    } catch (e) {
      if (version === this.epoch) {
        this.error = (e as Error).message
      }
    } finally {
      if (version === this.epoch) {
        this.busy = false
        this.openPendingThreadIfReady()
        this.refresh(false)
      }
    }
  }

  private async threadAction(target: Thread, action: string): Promise<void> {
    const api = this.api
    if (!api || !this.visible || this.busy || this.offline || this.sessionExpired) {
      return
    }
    const id = target.id
    const active = this.threads.find((t: Thread) => t.id === id)
    const archived = this.archived.find((t: Thread) => t.id === id)
    if (action === 'stop') {
      if (!this.current || this.current.id !== id || this.current.activeRunId !== target.activeRunId ||
        !isRunning(this.current)) {
        return
      }
    } else if (!(active || archived) || (action === 'unarchive' && !archived) ||
      ((action === 'archive' || action === 'settle') && !active)) {
      return
    }
    this.busy = true
    this.error = ''
    this.cancelReads()
    const version = this.epoch
    try {
      if (action === 'stop') {
        await api.stopThread(target, target.activeRunId)
      } else if (action === 'archive') {
        await api.archiveThread(id)
      } else if (action === 'unarchive') {
        await api.unarchiveThread(id)
      } else if (action === 'settle') {
        await api.settleThread(target)
      } else if (action === 'delete') {
        await api.deleteThread(id)
      } else {
        return
      }
      if (version !== this.epoch) {
        return
      }
      if (action === 'delete') {
        if (this.current?.id === id) {
          this.draft = ''
          this.persistDraft(id, '')
          this.pathStack.clear()
          this.leaveChat()
          this.busy = false
          this.refresh(false)
          return
        }
        this.persistDraft(id, '')
      }
      this.toast(action === 'stop' ? '已请求停止运行' : '操作成功')
    } catch (e) {
      if (version === this.epoch) {
        this.error = (e as Error).message
      }
    } finally {
      if (version === this.epoch) {
        this.busy = false
        this.refresh(false)
        if (this.current && this.splitView) {
          this.refreshInbox(false)
        }
      }
    }
  }

  private linkedThreadAction(id: string): (() => void) | undefined {
    const api = this.api
    const decoded = decodeURIComponent(id)
    const lookup = (key: string): Thread | undefined => this.threads.find((t: Thread) => t.id === key) ??
      this.archived.find((t: Thread) => t.id === key)
    const find = (): Thread | undefined => lookup(id) ?? (decoded !== id ? lookup(decoded) : undefined)
    if (!id || !api || !find()) {
      return undefined
    }
    return () => {
      const target = find()
      if (api !== this.api || !target) {
        this.toast('当前环境找不到此会话，请在电脑端打开')
      } else if (this.sending || this.unconfirmed) {
        this.toast('请先完成当前操作')
      } else if (target.id !== this.current?.id) {
        this.openThread(target, true)
      }
    }
  }

  private openThread(t: Thread, linked: boolean = false): void {
    if ((this.busy && !linked) || !this.navigationReady || !this.visible || !this.api) {
      return
    }
    this.stopUpdates()
    // A pending mutation owns the epoch and refreshes the new chat when it finishes.
    if (!this.busy) {
      this.cancelReads()
    }
    this.flushDraft()
    this.current = t
    this.syncBadge(true)
    this.draft = this.drafts.get(t.id) ?? ''
    this.unconfirmed = !!this.api.unconfirmedText(t.id)
    this.timeline.clearHistory()
    this.activity = emptyActivity()
    this.approvals = []
    this.inputs = []
    this.hasOtherPending = false
    this.error = ''
    this.timeline.atEnd = true
    const stack = this.pathStack.getAllPathName()
    if (stack[stack.length - 1] !== ROUTE_CHAT) {
      if (stack.length) {
        this.pathStack.clear(false)
      }
      this.pathStack.pushPath({ name: ROUTE_CHAT })
    }
    if (!this.busy) {
      this.refresh(true)
    }
  }

  private leaveChat(): void {
    this.stopUpdates()
    this.flushDraft()
    // Commands already cancelled reads. Preserve their epoch so completion
    // releases busy and refreshes the inbox even after the chat is gone.
    if (!this.busy) {
      this.cancelReads()
    }
    this.current = undefined
    this.unconfirmed = false
    this.timeline.clearHistory()
    this.activity = emptyActivity()
    this.approvals = []
    this.inputs = []
    this.hasOtherPending = false
    this.error = ''
    this.scheduleRefresh()
  }

  private discardMessage(): void {
    if (!this.current || !this.api || this.busy) {
      return
    }
    const id = this.current.id
    const original = this.api.unconfirmedText(id)
    if (!original) {
      return
    }
    this.api.discard(id)
    this.unconfirmed = false
    if (this.draft.trim() === original) {
      this.draft = ''
      this.persistDraft(id, '')
    }
    this.cancelReads()
    this.refresh(false)
  }

  private async submit(item?: Approval, decision: string = '', input?: InputRequest, values: Answer[] = [],
    owner: string = '', retry: boolean = false): Promise<void> {
    if (this.offline) {
      this.toast('当前离线，请恢复网络后重试')
      return
    }
    if (!this.visible || this.busy || !this.current || !this.api || this.sessionExpired) {
      return
    }
    const id = this.current.id
    const draft = retry ? this.api.unconfirmedText(id) ?? '' : this.draft.trim()
    if ((item || input) && owner !== id) {
      return
    }
    if ((item && !this.approvals.some((a: Approval) => JSON.stringify(a) === JSON.stringify(item))) ||
      (input && !this.inputs.some((i: InputRequest) => JSON.stringify(i) === JSON.stringify(input))) ||
      (!item && !input && !draft.trim())) {
      return
    }
    this.busy = true
    this.error = ''
    this.cancelReads()
    const version = this.epoch
    this.sending = !item && !input
    try {
      if (input) {
        await this.api.answer(this.current, input, values)
        if (version !== this.epoch || this.current?.id !== id) {
          return
        }
        this.inputs = this.inputs.filter((i: InputRequest) => i.requestId !== input.requestId)
        this.syncBadge(true)
        this.toast('已提交回答')
      } else if (item) {
        await this.api.decide(this.current, item, decision)
        if (version !== this.epoch || this.current?.id !== id) {
          return
        }
        this.approvals = this.approvals.filter((a: Approval) => a.requestId !== item.requestId)
        this.syncBadge(true)
        this.toast(decision === 'accept' ? '已允许本次操作' : '已拒绝请求')
      } else {
        await this.api.send(this.current, draft)
        if (version !== this.epoch) {
          return
        }
        if (this.draft.trim() === draft) {
          this.draft = ''
          this.persistDraft(id, '')
        }
      }
    } catch (e) {
      if (version === this.epoch) {
        if (!item && !input) {
          this.persistDraft(id, this.draft)
        }
        if (!this.sessionExpired && (item || input || !this.api.unconfirmedText(id))) {
          this.error = (e as Error).message
        }
      }
    } finally {
      if (version === this.epoch) {
        this.sending = false
        this.unconfirmed = !!this.current && !!this.api.unconfirmedText(this.current.id)
        this.busy = false
        this.openPendingThreadIfReady()
        this.refresh(false)
      }
    }
  }

  private async copyLocal(value: string, success: string = '代码已复制',
    failure: string = '复制失败，请长按选择代码'): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value)
      const property = data.getProperty()
      property.shareOption = pasteboard.ShareOption.LOCALDEVICE
      data.setProperty(property)
      await pasteboard.getSystemPasteboard().setData(data)
      this.toast(success)
    } catch {
      this.toast(failure)
    }
  }

  private copyThreadId(): void {
    if (this.current?.id) {
      this.copyLocal(this.current.id, '会话 ID 已复制到本机', '会话 ID 复制失败，请重试')
    }
  }

  private async enablePush(): Promise<void> {
    const api = this.api
    if (!api || this.pushBusy) {
      return
    }
    this.pushBusy = true
    this.pushToken = ''
    this.pushInfo = ''
    let permitted: boolean | undefined = undefined
    try {
      permitted = await notificationManager.isNotificationEnabled()
      if (!permitted && this.api === api) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext
        await notificationManager.requestEnableNotification(context)
        permitted = await notificationManager.isNotificationEnabled()
      }
      if (this.api !== api) {
        return
      }
      if (!permitted) {
        this.pushInfo = '通知权限被拒绝（系统设置中开启）'
        return
      }
      this.syncBadge(true)
      const token = await pushService.getToken()
      if (!token) {
        throw new Error('Push Kit')
      }
      if (this.api !== api) {
        return
      }
      this.pushToken = token
      this.pushInfo = '通知已授权 · 已获取 Push Kit 令牌 · ' + new Date().toLocaleString()
    } catch {
      if (this.api === api) {
        this.pushInfo = permitted === undefined ? '无法检查通知权限，请稍后重试' :
          (permitted ? 'Push Kit 令牌获取失败（检查签名/AGC/relay.py）' : '通知权限被拒绝（系统设置中开启）')
      }
    } finally {
      if (this.api === api) {
        this.pushBusy = false
      }
    }
  }

  private openSettings(): void {
    if (!this.busy && this.pathStack.getAllPathName().indexOf(ROUTE_SETTINGS) < 0) {
      this.pathStack.pushPath({ name: ROUTE_SETTINGS })
    }
  }

  onBackPress(): boolean {
    if (!this.isConnected) {
      return false
    }
    if (this.sending || this.unconfirmed) {
      return true
    }
    // ArkUI delegates Back from the last split destination to the page.
    // The chat has already saved its draft and stopped its subscription.
    if (this.splitView && this.pathStack.size() === 1) {
      this.pathStack.pop()
      return true
    }
    return false
  }

  @Builder
  pages(name: string) {
    if (name === ROUTE_CHAT) {
      ChatView({
        activity: $activity, models: $models, model: this.current?.modelSelection,
        runtime: this.current?.runtimeMode ?? '', interaction: this.current?.interactionMode ?? '',
        changeSetting: (id: string, setting: ThreadSetting) => { this.changeSetting(id, setting) },
        copyFilename: (name: string) => { this.copyLocal(name, '文件名已复制', '文件名复制失败') },
        timeline: $timeline, approvals: $approvals, inputs: $inputs, chatRefreshing: $chatRefreshing, draft: $draft,
        threadId: this.current?.id ?? '', threadTitle: this.current?.title ?? '',
        reading: this.reading, status: this.current ? formatThreadStatus(this.current) : '',
        subagents: this.current ? subagentLabel(this.current) : '',
        running: !!this.current && isRunning(this.current), runId: this.current?.activeRunId ?? '',
        busy: this.busy, sending: this.sending, error: this.error, offline: this.offline, connection: this.connection,
        chatDensity: this.chatDensity, hasOtherPending: this.hasOtherPending,
        refresh: () => { this.refresh(true) },
        leaveChat: () => this.leaveChat(), popChat: () => { this.pathStack.pop() },
        toggleDensity: () => this.toggleDensity(),
        copyThreadId: () => this.copyThreadId(),
        copyCode: (text: string) => { this.copyLocal(text) },
        copyLink: (text: string) => { this.copyLocal(text, '已复制到本机', '复制失败，请重试') },
        threadAction: (id: string) => this.linkedThreadAction(id),
        copyMessage: (text: string) => {
          this.copyLocal(text, '消息已复制', '消息复制失败，请长按选择消息')
        },
        copied: (message: string) => this.toast(message),
        sendMessage: () => { this.submit() },
        editDraft: (value: string) => this.editDraft(value),
        stopRun: (id: string, run: string) => {
          if (this.current?.id === id && (this.current.activeRunId ?? '') === run) {
            this.threadAction(this.current, 'stop')
          }
        },
        unconfirmed: this.unconfirmed,
        retryMessage: () => { this.submit(undefined, '', undefined, [], '', true) },
        discardMessage: () => this.discardMessage(),
        decide: (item: Approval, decision: string, owner: string) => {
          this.submit(item, decision, undefined, [], owner)
        },
        answer: (input: InputRequest, values: Answer[], owner: string) => {
          this.submit(undefined, '', input, values, owner)
        }
      })
    } else if (name === ROUTE_SETTINGS) {
      SettingsView({
        offline: this.offline, isConnected: this.isConnected, connection: this.connection,
        reconnectCount: this.reconnectCount, origin: this.api?.getOrigin() ?? '',
        environmentId: this.environmentId, environmentLabel: this.environmentLabel(),
        relayUrl: this.saved?.origin ?? this.relayAddress, environments: this.saved?.environments ?? [],
        switchEnvironment: (id: string) => this.switchEnvironment(id),
        pushInfo: this.pushInfo, canCopyPush: !!this.pushToken, pushBusy: this.pushBusy,
        dpopThumbprint: this.dpopThumbprint, dpopError: this.dpopError,
        enablePush: () => { this.enablePush() },
        copyDiagnostics: (summary: string) => { this.copyLocal(summary, '已复制诊断摘要', '诊断摘要复制失败，请重试') },
        copyPush: () => { this.copyLocal(this.pushToken, '推送令牌已复制到本机', '令牌复制失败，请重试') },
        checkDpopKey: () => { this.checkDpopKey() },
        disconnect: () => this.disconnect(),
        onClose: () => this.scheduleRefresh()
      })
    }
  }

  build() {
    Column() {
      if (this.isConnected) {
        if (this.sessionExpired) {
          Button('会话已过期 · 重新连接', { type: ButtonType.Normal })
            .width('100%').height(48).fontColor(TEXT_WARN).backgroundColor(SURFACE_WARN)
            .enabled(!this.busy)
            .onClick(() => this.reconnectEnvironment())
        }
        Navigation(this.pathStack) {
          InboxView({
            offline: this.offline, openSettings: () => this.openSettings(),
            inbox: $inbox, filter: $filter, listRefreshing: $listRefreshing,
            reading: this.reading && !this.current, projects: $projects, disabled: this.busy || this.offline || this.sessionExpired,
            createThread: (projectId: string, first: string) => this.createThread(projectId, first),
            threadAction: (t: Thread, action: string) => { this.threadAction(t, action) },
            query: this.query, inboxSort: this.inboxSort, error: this.error,
            selectedId: this.splitView ? this.current?.id ?? '' : '',
            queryChanged: (value: string) => {
              this.query = value
              this.updateInbox(this.threads)
            },
            toggleSort: () => this.toggleSort(),
            clearFilters: () => this.clearFilters(),
            refreshInbox: () => { this.refreshInbox() },
            openThread: (thread: Thread) => this.openThread(thread)
          })
        }
        .layoutWeight(1)
        .mode(NavigationMode.Auto)
        .attributeModifier(this.inboxNavigation)
        .onNavigationModeChange((mode: NavigationMode) => {
          this.splitView = mode === NavigationMode.Split
        })
        .navBarWidth('36%')
        .navBarWidthRange([320, 432])
        .minContentWidth(360)
        .hideTitleBar(true)
        .navDestination(this.pages)
        .onAppear(() => {
          this.navigationReady = true
          this.openPendingThreadIfReady()
        })
        .onDisAppear(() => {
          this.navigationReady = false
        })
        .backgroundColor(BG)
      } else {
        Navigation(this.pathStack) {
          LoginView({
            connectMode: $connectMode, relayAddress: $relayAddress, clerkSession: $clerkSession,
            issuer: $issuer, clientId: $clientId, keyText: $keyText, error: $error,
            clerkEmail: $clerkEmail, clerkCode: $clerkCode, clerkPassword: $clerkPassword,
            clerkUsePassword: $clerkUsePassword, clerkCodeSent: $clerkCodeSent,
            clerkResendSeconds: $clerkResendSeconds,
            clerkSecondStage: $clerkSecondStage,
            clerkSecondFactorStrategy: $clerkSecondFactorStrategy,
            clerkSecondFactorCode: $clerkSecondFactorCode,
            clerkSecondFactorPrepared: $clerkSecondFactorPrepared,
            address: this.address, offline: this.offline, reading: this.reading, waiting: this.waiting,
            connectReady: this.connectReady, saved: this.saved, hosts: this.hosts,
            restoringDirect: this.restoringDirect, retryOrigin: this.retryOrigin,
            cancelRestore: () => this.cancelDirectRestore(),
            retryDirect: () => {
              const context = this.hostContext()
              if (context) {
                this.restoreDirect(context, true)
              }
            },
            resetConnect: () => this.resetConnect(),
            clearClerk: () => this.clearClerkFlow(),
            switchClerkMode: (usePassword: boolean) => { this.switchClerkMode(usePassword) },
            sendCode: () => { this.sendClerkCode() },
            sendSecondFactor: () => { this.sendSecondFactorCode() },
            loginClerk: () => { this.loginWithClerk() },
            signIn: () => { this.signIn() },
            checkConnect: () => { this.checkConnect() },
            connect: (id?: string) => { this.connect(id) },
            selectHost: (origin: string) => this.selectHost(origin),
            removeHost: (origin: string) => this.removeHost(origin),
            openSettings: () => this.openSettings()
          })
        }
        .hideTitleBar(true)
        .mode(NavigationMode.Stack)
        .navDestination(this.pages)
        .backgroundColor(BG)
      }
    }
    .onAppear(() => this.restoreConnect())
    .width('100%')
    .height('100%')
    .backgroundColor(BG)
  }
}
