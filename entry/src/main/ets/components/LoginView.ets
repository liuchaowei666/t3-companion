import { PrimaryButton } from './PrimaryButton'
import { directHostHint } from '../ConnectHttp'
import { HostProfile, EnvironmentSummary, SavedEnvironments } from '../Storage'
import { OfflinePill } from './OfflinePill'
import { BG, SURFACE, SURFACE_USER, ACCENT, TEXT_MAIN, TEXT_MUTED, OUTLINE,
  TEXT_ERROR, CONTROL } from './Theme'

const RELAY_HTTPS: RegExp = /^https:\/\/[a-zA-Z0-9.-]+(:[0-9]{1,5})?\/?$/
const RELAY_HOSTPORT: RegExp = /^[a-zA-Z0-9.-]+(:[0-9]{1,5})?\/?$/

function relayInputValid(value: string): boolean {
  const raw = value.trim()
  return RELAY_HTTPS.test(raw) || RELAY_HOSTPORT.test(raw)
}

function relayInputHint(value: string): string {
  const raw = value.trim()
  if (!raw) {
    return '请向工作站管理员获取 Relay 地址，或查看电脑端的 Connect 配置。'
  }
  if (RELAY_HTTPS.test(raw)) {
    return '地址格式正确，登录后将同步工作环境。'
  }
  if (RELAY_HOSTPORT.test(raw)) {
    return '将自动补全为 https://' + raw.replace(/\/$/, '')
  }
  return '请填写 HTTPS 地址，可包含端口，请去掉路径、参数和账号信息。'
}

@Component
export struct LoginView {
  @Link connectMode: boolean
  @Link relayAddress: string
  @Link clerkSession: string
  @Link issuer: string
  @Link clientId: string
  @Link keyText: string
  @Link error: string
  @Link clerkEmail: string
  @Link clerkCode: string
  @Link clerkPassword: string
  @Link clerkUsePassword: boolean
  @Link clerkCodeSent: boolean
  @Link clerkResendSeconds: number
  @Link clerkSecondStage: boolean
  @Link clerkSecondFactorStrategy: string
  @Link clerkSecondFactorCode: string
  @Link clerkSecondFactorPrepared: boolean
  @State errorTarget: string = 'clerk'
  @State showAdvanced: boolean = false
  @Prop address: string = ''
  @Prop offline: boolean = false
  @Prop restoringDirect: boolean = false
  @Prop retryOrigin: string = ''
  @Require cancelRestore: () => void = () => {}
  @Require retryDirect: () => void = () => {}
  @Prop reading: boolean = false
  @Prop waiting: boolean = false
  @Prop connectReady: boolean = false
  @Prop saved: SavedEnvironments | undefined = undefined
  @Prop hosts: HostProfile[] = []
  @Require resetConnect: () => void = () => {}
  @Require clearClerk: () => void = () => {}
  @Require switchClerkMode: (usePassword: boolean) => void = () => {}
  @Require sendCode: () => void = () => {}
  @Require sendSecondFactor: () => void = () => {}
  @Require loginClerk: () => void = () => {}
  @Require signIn: () => void = () => {}
  @Require checkConnect: () => void = () => {}
  @Require connect: (environmentId?: string) => void = () => {}
  @Require selectHost: (origin: string) => void = () => {}
  @Require removeHost: (origin: string) => void = () => {}
  @Require openSettings: () => void = () => {}

  private focusField(id: string): void {
    try {
      this.getUIContext().getFocusController().requestFocus(id)
    } catch {
      // Focus transfer is best-effort when the target field is not mounted.
    }
  }

  private submitLogin(target: string, action: () => void): void {
    this.errorTarget = target
    action()
  }

  private activeErrorTarget(): string {
    if (!this.connectMode) {
      return 'direct'
    }
    if (this.connectReady) {
      return 'environment'
    }
    if (this.showAdvanced && (this.errorTarget === 'browser' || this.errorTarget === 'session')) {
      return this.errorTarget
    }
    if (this.clerkSecondStage) {
      if (this.errorTarget === 'fallback' || !this.clerkSecondFactorStrategy) {
        return 'fallback'
      }
      if (this.errorTarget === 'factor' || !this.clerkSecondFactorPrepared) {
        return 'factor'
      }
    }
    return 'clerk'
  }

  private directReady(): boolean {
    return !this.reading && !!this.address.trim() && !!this.keyText.trim()
  }

  @Builder
  fieldLabel(label: string) {
    Text(label).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN)
      .width('100%').margin({ bottom: -5 })
  }

  @Builder
  inlineError(target: string) {
    if (this.error && this.activeErrorTarget() === target) {
      Text(this.error).fontColor(TEXT_ERROR).fontSize(13).lineHeight(19).width('100%')
    }
  }

  @Builder
  modeButton(label: string, connect: boolean) {
    Button(label, { type: ButtonType.Normal })
      .accessibilityText(label)
      .layoutWeight(1)
      .height(44)
      .fontSize(15)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.connectMode === connect ? ACCENT : TEXT_MUTED)
      .backgroundColor(this.connectMode === connect ? BG : Color.Transparent)
      .borderRadius(24)
      .accessibilitySelected(this.connectMode === connect)
      .enabled(!this.reading || this.restoringDirect)
      .onClick(() => {
        if (this.connectMode !== connect) {
          this.cancelRestore()
          this.resetConnect()
          this.keyText = ''
          this.connectMode = connect
        }
      })
  }

  @Builder
  factorButton(label: string, password: boolean) {
    Button(label, { type: ButtonType.Normal })
      .accessibilityText(label)
      .accessibilitySelected(this.clerkUsePassword === password)
      .layoutWeight(1)
      .height(44)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.clerkUsePassword === password ? ACCENT : TEXT_MUTED)
      .backgroundColor(this.clerkUsePassword === password ? BG : Color.Transparent)
      .borderRadius(24)
      .enabled(!this.reading && !this.waiting)
      .onClick(() => {
        if (this.clerkUsePassword !== password) {
          this.switchClerkMode(password)
        }
      })
  }

  @Builder
  advancedOptions() {
    Column({ space: 10 }) {
      this.fieldLabel('登录服务地址')
      TextInput({ placeholder: 'https://accounts.example.com', text: this.issuer })
        .id('login-issuer')
        .accessibilityText('登录服务地址')
        .type(InputType.URL).fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
        .backgroundColor(CONTROL).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
        .enabled(!this.reading && !this.waiting)
        .enterKeyType(EnterKeyType.Next)
        .onChange((value: string) => {
          this.issuer = value
          this.error = ''
        })
        .onSubmit(() => {
          if (!this.reading && !this.waiting) {
            this.focusField('login-client-id')
          }
        })
      this.fieldLabel('客户端 ID')
      TextInput({ placeholder: '由管理员提供的公开 ID', text: this.clientId })
        .id('login-client-id')
        .accessibilityText('客户端 ID')
        .enableAutoFill(false).fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
        .backgroundColor(CONTROL).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
        .enabled(!this.reading && !this.waiting)
        .enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => {
          this.clientId = value
          this.error = ''
        })
      Text('使用浏览器登录前，请向管理员获取登录服务地址和客户端 ID。已有会话令牌也可以直接验证。')
        .fontSize(13).lineHeight(19).fontColor(TEXT_MUTED)
      if (this.waiting) {
        Button('等待浏览器返回 · 取消登录').width('100%').height(46).borderRadius(16)
          .accessibilityText('取消登录')
          .backgroundColor(CONTROL).fontColor(TEXT_MAIN).enabled(!this.reading)
          .onClick(() => this.resetConnect())
      } else {
        this.inlineError('browser')
        Button('用系统浏览器登录').width('100%').height(46).borderRadius(16)
          .accessibilityText('用系统浏览器登录')
          .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
          .enabled(!this.reading && !!this.issuer.trim() && !!this.clientId.trim() && !!this.relayAddress.trim())
          .onClick(() => this.submitLogin('browser', this.signIn))
        this.fieldLabel('Connect 会话令牌')
        TextInput({ placeholder: '粘贴已有的登录令牌', text: this.clerkSession })
          .accessibilityText('Connect 会话令牌')
          .type(InputType.Password).enableAutoFill(false).showPasswordIcon(true)
          .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
          .backgroundColor(CONTROL).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
          .enabled(!this.reading && !!this.relayAddress.trim())
          .onChange((value: string) => {
            this.clerkSession = value
            this.error = ''
          })
        this.inlineError('session')
        Button(this.reading ? '正在验证…' : '验证令牌并同步环境')
          .accessibilityText(this.reading ? '正在验证' : '验证令牌并同步环境')
          .width('100%').height(46).borderRadius(16).backgroundColor(CONTROL).fontColor(TEXT_MAIN)
          .enabled(!this.reading && !!this.clerkSession.trim() && !!this.relayAddress.trim())
          .onClick(() => this.submitLogin('session', this.checkConnect))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .backgroundColor(SURFACE)
    .borderRadius(16)
  }

  @Builder
  connectView() {
    Column({ space: 12 }) {
      if (!this.connectReady) {
        this.fieldLabel('Relay 地址')
        TextInput({ placeholder: 'https://relay.example.com', text: this.relayAddress })
          .id('login-relay')
          .accessibilityText('Relay HTTPS 地址')
          .type(InputType.URL).fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
          .backgroundColor(SURFACE).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
          .enabled(!this.reading && !this.waiting)
          .enterKeyType(EnterKeyType.Next)
          .onChange((value: string) => {
            this.relayAddress = value
            this.clerkSession = ''
            this.error = ''
            this.clearClerk()
          })
          .onSubmit(() => {
            if (!this.reading && !this.waiting && !this.clerkSecondStage) {
              this.focusField('login-email')
            }
          })
        Text(relayInputHint(this.relayAddress))
          .fontSize(12).lineHeight(18)
          .fontColor(this.relayAddress.trim() && !relayInputValid(this.relayAddress) ? TEXT_ERROR : TEXT_MUTED)
        if (!this.clerkSecondStage) {
          Row({ space: 4 }) {
            this.factorButton('验证码登录', false)
            this.factorButton('密码登录', true)
          }
          .width('100%')
          .padding(4)
          .backgroundColor(CONTROL)
          .borderRadius(16)
        }
        this.fieldLabel('工作邮箱')
        TextInput({ placeholder: 'name@example.com', text: this.clerkEmail })
          .id('login-email')
          .accessibilityText('邮箱地址')
          .type(InputType.Email).enableAutoFill(false)
          .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
          .backgroundColor(SURFACE).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
          .enabled(!this.reading && !this.waiting && !this.clerkSecondStage)
          .enterKeyType(EnterKeyType.Next)
          .onChange((value: string) => {
            this.clerkEmail = value
            this.error = ''
            this.clearClerk()
          })
          .onSubmit(() => {
            if (this.reading || this.waiting || this.clerkSecondStage) {
              return
            }
            if (this.clerkUsePassword) {
              this.focusField('login-password')
            } else if (this.clerkCodeSent) {
              this.focusField('login-code')
            } else {
              this.submitLogin('clerk', this.sendCode)
            }
          })
        if (this.clerkSecondStage) {
          Text('两步验证')
            .fontSize(16).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN)
          if (this.clerkSecondFactorStrategy === 'totp') {
            Text('请输入身份验证器中的 6 位动态验证码。')
              .fontSize(13).lineHeight(19).fontColor(TEXT_MUTED)
          } else if (this.clerkSecondFactorStrategy === 'email_code') {
            Text(this.clerkSecondFactorPrepared ? '两步验证码已发送至 ' + this.clerkEmail.trim() :
              '点击下方按钮发送两步验证码到邮箱。')
              .fontSize(13).lineHeight(19).fontColor(TEXT_MUTED).width('100%').maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          } else if (this.clerkSecondFactorStrategy === 'phone_code') {
            Text(this.clerkSecondFactorPrepared ? '两步验证码已发送至绑定的手机。' :
              '点击下方按钮发送两步验证码到绑定手机。')
              .fontSize(13).lineHeight(19).fontColor(TEXT_MUTED)
          } else {
            Text('此账号启用了暂不支持的两步验证方式，请在高级选项中改用浏览器登录。')
              .fontSize(13).lineHeight(19).fontColor(TEXT_ERROR)
          }
          if (this.clerkSecondFactorStrategy !== '') {
            this.fieldLabel('两步验证码')
            TextInput({ placeholder: this.clerkSecondFactorStrategy === 'totp' ? '6 位动态验证码' : '两步验证码',
              text: this.clerkSecondFactorCode })
              .id('login-second-code')
              .accessibilityText(this.clerkSecondFactorStrategy === 'totp' ? '身份验证器动态验证码' : '两步验证验证码')
              .type(InputType.Number).maxLength(10)
              .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
              .backgroundColor(SURFACE).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
              .enabled(!this.reading && !this.waiting)
              .enterKeyType(EnterKeyType.Done)
              .onChange((value: string) => {
                this.clerkSecondFactorCode = value.replace(/[^0-9]/g, '')
                this.error = ''
              })
              .onSubmit(() => {
                if (!this.reading && !this.waiting && this.clerkSecondFactorPrepared &&
                  this.clerkSecondFactorCode.trim().length >= 4) {
                  this.submitLogin('clerk', this.loginClerk)
                }
              })
            this.inlineError('clerk')
            PrimaryButton({
              label: this.reading ? '正在验证…' : '验证并登录',
              description: this.reading ? '正在验证两步验证码' : '验证两步验证码并登录',
              available: !this.reading && !this.waiting && this.clerkSecondFactorPrepared &&
                this.clerkSecondFactorCode.trim().length >= 4,
              action: () => this.submitLogin('clerk', this.loginClerk)
            })
            if (this.clerkSecondFactorStrategy === 'email_code' || this.clerkSecondFactorStrategy === 'phone_code') {
              this.inlineError('factor')
              Button(this.clerkResendSeconds > 0 ? '重新发送两步验证码 (' + this.clerkResendSeconds + 's)' :
                (this.clerkSecondFactorPrepared ? '重新发送两步验证码' : '发送两步验证码'))
                .accessibilityText(this.clerkResendSeconds > 0 ?
                  '重新发送两步验证码，' + this.clerkResendSeconds + ' 秒后可重试' : '发送两步验证码')
                .width('100%').height(44).borderRadius(16)
                .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
                .enabled(!this.reading && !this.waiting && this.clerkResendSeconds === 0)
                .onClick(() => this.submitLogin('factor', this.sendSecondFactor))
            }
          }
          this.inlineError('fallback')
          Button('改用浏览器登录')
            .accessibilityText('改用系统浏览器登录')
            .width('100%').height(44).borderRadius(16)
            .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
            .enabled(!this.reading && !this.waiting && !!this.issuer.trim() && !!this.clientId.trim() &&
              !!this.relayAddress.trim())
            .onClick(() => this.submitLogin('fallback', this.signIn))
          Text('请先在高级选项中填写登录服务地址和客户端 ID。')
            .fontSize(12).lineHeight(18).fontColor(TEXT_MUTED)
          Button('取消登录')
            .accessibilityText('取消登录')
            .width('100%').height(44).borderRadius(16)
            .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
            .enabled(!this.reading && !this.waiting)
            .onClick(() => this.resetConnect())
          Text('验证码只用于本次验证，不会保存在设备上。')
            .fontSize(12).lineHeight(18).fontColor(TEXT_MUTED)
        } else if (this.clerkUsePassword) {
          this.fieldLabel('密码')
          TextInput({ placeholder: '输入账号密码', text: this.clerkPassword })
            .id('login-password')
            .accessibilityText('账号密码')
            .type(InputType.Password).enableAutoFill(false).showPasswordIcon(true)
            .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
            .backgroundColor(SURFACE).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
            .enabled(!this.reading && !this.waiting)
            .enterKeyType(EnterKeyType.Done)
            .onChange((value: string) => {
              this.clerkPassword = value
              this.error = ''
            })
            .onSubmit(() => {
              if (!this.reading && !this.waiting && !!this.relayAddress.trim() &&
                !!this.clerkEmail.trim() && !!this.clerkPassword) {
                this.submitLogin('clerk', this.loginClerk)
              }
            })
          this.inlineError('clerk')
          PrimaryButton({
            label: this.reading ? '正在登录…' : '登录并同步环境',
            description: this.reading ? '正在登录' : '登录并同步环境',
            available: !this.reading && !this.waiting && !!this.relayAddress.trim() && !!this.clerkEmail.trim() &&
              !!this.clerkPassword,
            action: () => this.submitLogin('clerk', this.loginClerk)
          })
          Button('取消登录')
            .accessibilityText('取消登录')
            .width('100%').height(44).borderRadius(16)
            .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
            .enabled(!this.reading && !this.waiting)
            .onClick(() => this.resetConnect())
          Text('密码只用于本次登录，不会保存在设备上。')
            .fontSize(12).lineHeight(18).fontColor(TEXT_MUTED)
        } else if (!this.clerkCodeSent) {
          this.inlineError('clerk')
          PrimaryButton({
            label: this.reading ? '正在发送…' : '发送验证码',
            description: this.reading ? '正在发送验证码' : '发送邮箱验证码',
            available: !this.reading && !this.waiting && !!this.clerkEmail.trim() && !!this.relayAddress.trim(),
            action: () => this.submitLogin('clerk', this.sendCode)
          })
        } else {
          Text('验证码已发送至 ' + this.clerkEmail.trim())
            .fontSize(13).fontColor(TEXT_MUTED).width('100%').maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          this.fieldLabel('邮箱验证码')
          TextInput({ placeholder: '输入 6 位验证码', text: this.clerkCode })
            .id('login-code')
            .accessibilityText('邮箱验证码')
            .type(InputType.Number).maxLength(10)
            .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED)
            .backgroundColor(SURFACE).height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 }).borderRadius(16)
            .enabled(!this.reading && !this.waiting)
            .enterKeyType(EnterKeyType.Done)
            .onChange((value: string) => {
              this.clerkCode = value.replace(/[^0-9]/g, '')
              this.error = ''
            })
            .onSubmit(() => {
              if (!this.reading && !this.waiting && !!this.relayAddress.trim() &&
                !!this.clerkEmail.trim() && this.clerkCode.trim().length >= 4) {
                this.submitLogin('clerk', this.loginClerk)
              }
            })
          this.inlineError('clerk')
          PrimaryButton({
            label: this.reading ? '正在登录…' : '登录并同步环境',
            description: this.reading ? '正在登录' : '登录并同步环境',
            available: !this.reading && !this.waiting && !!this.relayAddress.trim() && !!this.clerkEmail.trim() &&
              this.clerkCode.trim().length >= 4,
            action: () => this.submitLogin('clerk', this.loginClerk)
          })
          Button(this.clerkResendSeconds > 0 ? '重新发送验证码 (' + this.clerkResendSeconds + 's)' : '重新发送验证码')
            .accessibilityText(this.clerkResendSeconds > 0 ? '重新发送验证码，' + this.clerkResendSeconds + ' 秒后可重试' :
              '重新发送验证码')
            .width('100%').height(44).borderRadius(16)
            .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
            .enabled(!this.reading && !this.waiting && this.clerkResendSeconds === 0 &&
              !!this.clerkEmail.trim() && !!this.relayAddress.trim())
            .onClick(() => this.submitLogin('clerk', this.sendCode))
          Button('取消登录')
            .accessibilityText('取消登录')
            .width('100%').height(44).borderRadius(16)
            .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
            .enabled(!this.reading && !this.waiting)
            .onClick(() => this.resetConnect())
          Text('验证码只用于本次登录，不会保存在设备上。')
            .fontSize(12).lineHeight(18).fontColor(TEXT_MUTED)
        }
        Button(this.showAdvanced ? '收起高级选项  ⌃' : '高级选项  ⌄', { type: ButtonType.Normal })
          .accessibilityText('高级登录选项')
          .width('100%').height(44).borderRadius(24)
          .backgroundColor(Color.Transparent).fontColor(TEXT_MUTED).fontSize(13)
          .enabled(!this.reading && !this.waiting)
          .onClick(() => {
            this.showAdvanced = !this.showAdvanced
          })
        if (this.showAdvanced) {
          this.advancedOptions()
        }
      } else {
        Text(this.relayAddress).fontColor(TEXT_MAIN).fontSize(14)
      }
      if (this.connectReady) {
        Text('已登录，已安全连接到 Relay').fontColor(ACCENT).fontSize(13)
      } else if (this.clerkSession) {
        Text('会话令牌待验证').fontColor(TEXT_MUTED).fontSize(13)
      }
      if (this.saved && this.saved.origin === this.relayAddress.trim()) {
        Text(this.connectReady ? (this.reading ? '正在连接环境…' : '选择环境') : '上次同步的环境')
          .fontColor(TEXT_MAIN).fontSize(16).fontWeight(FontWeight.Medium).margin({ top: 8 })
        if (!this.saved.environments.length) {
          Text('没有已关联的环境').fontSize(14).fontColor(TEXT_MUTED)
        }
        if (this.connectReady) {
          this.inlineError('environment')
        }
        ForEach(this.saved.environments, (env: EnvironmentSummary) => {
          if (this.connectReady) {
            Button(env.label + '  ›', { type: ButtonType.Normal }).fontSize(16).fontColor(TEXT_MAIN)
              .accessibilityText('连接环境 ' + env.label)
              .backgroundColor(SURFACE).borderRadius(16).width('100%').height(50)
              .enabled(!this.reading).onClick(() => this.connect(env.environmentId))
          } else {
            Text(env.label).fontSize(15).fontColor(TEXT_MUTED).padding(14)
              .backgroundColor(SURFACE).borderRadius(16).width('100%')
          }
        }, (env: EnvironmentSummary) => (this.connectReady ? 'live:' : 'saved:') + env.environmentId + ':' + env.label)
      }
      if (this.connectReady) {
        Button('断开 T3 Connect').width('100%').height(46).borderRadius(16)
          .accessibilityText('断开 T3 Connect')
          .backgroundColor(CONTROL).fontColor(TEXT_MAIN).enabled(!this.reading)
          .onClick(() => this.resetConnect())
      }
      Text('仅在本机保存连接配置和环境列表，不保存登录凭据。')
        .fontSize(12).lineHeight(18).fontColor(TEXT_MUTED)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  recentHosts() {
    Column({ space: 6 }) {
      Text('最近连接').fontSize(12).fontColor(TEXT_MUTED)
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.hosts, (host: HostProfile) => {
            Row() {
              Button({ type: ButtonType.Normal }) {
                Text(host.label)
                  .fontSize(14)
                  .fontColor(this.address === host.origin ? ACCENT : TEXT_MAIN)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 204 })
              }
              .height(44)
              .padding({ left: 14, right: 6 })
              .backgroundColor(Color.Transparent)
              .accessibilityText('填入主机 ' + host.label)
              .accessibilitySelected(this.address === host.origin)
              .onClick(() => this.selectHost(host.origin))
              Button('×', { type: ButtonType.Circle })
                .width(44).height(44)
                .fontSize(19).fontColor(TEXT_MUTED)
                .backgroundColor(Color.Transparent)
                .accessibilityText('移除最近主机 ' + host.label)
                .onClick(() => this.removeHost(host.origin))
            }
            .borderRadius(20)
            .backgroundColor(this.address === host.origin ? SURFACE_USER : SURFACE)
          }, (host: HostProfile) => host.origin)
        }
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .enabled(!this.reading)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Row({ space: 12 }) {
          Text('T3 Code').fontColor(TEXT_MAIN).fontWeight(FontWeight.Bold).fontSize(24)
          if (this.offline) {
            OfflinePill()
          }
          Blank()
          Button('设置').height(44).fontSize(15).fontColor(TEXT_MAIN).backgroundColor(SURFACE)
            .accessibilityText('设备设置，查看诊断与版本')
            .enabled(!this.reading && !this.waiting)
            .onClick(() => this.openSettings())
        }
        .width('100%')
        Text('连接工作站')
          .fontSize(22).margin({ top: 22, bottom: 6 })
          .fontColor(TEXT_MAIN)
          .fontWeight(FontWeight.Bold)
        Row({ space: 4 }) {
          this.modeButton('主机直连', false)
          this.modeButton('T3 Connect', true)
        }
        .width('100%')
        .padding(4)
        .backgroundColor(CONTROL)
        .borderRadius(28)

        if (this.connectMode) {
          this.connectView()
        } else {
          Text('使用 T3 主机的 HTTPS 地址和会话令牌连接。')
            .fontColor(TEXT_MUTED)
            .fontSize(14)
            .lineHeight(22)

          if (this.hosts.length) {
            this.recentHosts()
          }
          Column({ space: 12 }) {
            this.fieldLabel('主机地址')
            TextInput({ placeholder: 'https://host.example.com', text: this.address })
              .id('host-address')
              .accessibilityText('主机 HTTPS 地址')
              .type(InputType.URL)
              .fontColor(TEXT_MAIN)
              .placeholderColor(TEXT_MUTED)
              .backgroundColor(SURFACE)
              .height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 })
              .enabled(!this.reading)
              .borderRadius(16)
              .enterKeyType(EnterKeyType.Next)
              .onChange((v: string) => {
                this.selectHost(v)
              })
              .onSubmit(() => {
                if (!this.reading) {
                  this.focusField('host-token')
                }
              })

            if (this.address.trim()) {
              Text(directHostHint(this.address)).width('100%').fontSize(13).fontColor(TEXT_MUTED)
            }
            this.fieldLabel('会话令牌')
            TextInput({ placeholder: '粘贴主机提供的会话令牌', text: this.keyText })
              .id('host-token')
              .accessibilityText('主机会话令牌')
              .type(InputType.Password)
              .enableAutoFill(false)
              .showPasswordIcon(true)
              .fontColor(TEXT_MAIN)
              .placeholderColor(TEXT_MUTED)
              .backgroundColor(SURFACE)
              .height(54).fontSize(16).border({ width: 1, color: OUTLINE, radius: 16 })
              .enabled(!this.reading)
              .borderRadius(16)
              .enterKeyType(EnterKeyType.Done)
              .onChange((v: string) => {
                this.cancelRestore()
                this.keyText = v
                this.error = ''
              })
              .onSubmit(() => {
                if (this.directReady()) {
                  this.connect()
                }
              })
          }
          .width('100%')

          this.inlineError('direct')
          PrimaryButton({
            label: this.reading ? '正在连接…' : '连接',
            description: this.reading ? '正在连接' : '连接主机',
            available: this.directReady(),
            action: () => this.connect()
          })

          if (this.restoringDirect) {
            Button('取消自动连接').width('100%').height(48)
              .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
              .onClick(() => this.cancelRestore())
          } else if (!this.reading && !this.keyText && this.retryOrigin && this.retryOrigin === this.address) {
            Button('重试上次连接').width('100%').height(48)
              .backgroundColor(CONTROL).fontColor(TEXT_MAIN)
              .onClick(() => this.retryDirect())
          }
          Text('本机保留最近 8 台主机的地址和使用时间。会话令牌通过系统安全存储加密保存，断开连接后自动清除。')
            .fontColor(TEXT_MUTED)
            .fontSize(12)
            .lineHeight(18)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .constraintSize({ maxWidth: 540 })
      .padding({ left: 24, right: 24, top: 16, bottom: 24 })
      .width('100%')
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .backgroundColor(BG)
  }
}
