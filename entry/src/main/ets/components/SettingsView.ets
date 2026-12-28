import { PrimaryButton } from './PrimaryButton'
import { EnvironmentSummary } from '../Storage'
import { DiagnosticsCard } from './DiagnosticsCard'
import { HAIRLINE, BG, SURFACE, SURFACE_USER, ACCENT, TEXT_MAIN, TEXT_MUTED, DANGER,
  ON_DANGER, TEXT_ERROR, CONTROL } from './Theme'

@Component
export struct SettingsView {
  @Prop offline: boolean = false
  @Prop isConnected: boolean = false
  @Prop connection: string = '未连接'
  @Prop reconnectCount: number = 0
  @Prop origin: string = ''
  @Prop environmentId: string = ''
  @Prop environmentLabel: string = ''
  @Prop relayUrl: string = ''
  @Prop environments: EnvironmentSummary[] = []
  @State choosing: boolean = false
  @Require switchEnvironment: (id: string) => void = () => {}
  @Prop pushInfo: string = ''
  @Prop pushBusy: boolean = false
  @Prop canCopyPush: boolean = false
  @Prop dpopThumbprint: string = ''
  @Prop dpopError: string = ''
  @Require enablePush: () => void = () => {}
  @Require copyPush: () => void = () => {}
  @Require copyDiagnostics: (summary: string) => void = () => {}
  @Require checkDpopKey: () => void = () => {}
  @Require disconnect: () => void = () => {}
  @Require onClose: () => void = () => {}

  private confirmDisconnect(): void {
    this.getUIContext().showAlertDialog({
      title: '断开连接？',
      message: '断开后将清除本次连接的草稿，需要重新登录。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认断开', action: () => this.disconnect() }
    })
  }

  @Builder
  connectedSettings() {
    Column({ space: 6 }) {
      Text(this.environmentId ? '已通过 T3 Connect 连接' : '已直连工作站')
        .fontSize(12).fontColor(TEXT_MUTED)
      Text(this.environmentId ? this.environmentLabel : this.origin)
        .fontSize(17).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN)
      if (this.relayUrl && (this.environmentId || this.environments.length)) {
        Text((this.environmentId ? '中继地址  ' : '上次使用的中继地址  ') + this.relayUrl)
          .fontSize(13).fontColor(TEXT_MUTED)
      }
      if (this.environments.length) {
        Button(this.choosing ? '收起环境列表' : '切换环境')
          .width('100%').height(44).fontColor(ACCENT).backgroundColor(SURFACE_USER).enabled(!this.pushBusy)
          .onClick(() => { this.choosing = !this.choosing })
        if (this.choosing) {
          Text('切换会断开当前连接，当前草稿仅保存在原环境。重新登录后连接所选环境。').fontSize(13).fontColor(TEXT_MUTED)
          ForEach(this.environments, (env: EnvironmentSummary) => {
            Button(env.label + (env.environmentId === this.environmentId ? ' · 当前' : '  ›'))
              .width('100%').height(44).fontColor(TEXT_MAIN).backgroundColor(CONTROL)
              .enabled(!this.pushBusy && env.environmentId !== this.environmentId)
              .onClick(() => this.switchEnvironment(env.environmentId))
          }, (env: EnvironmentSummary) => env.environmentId)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(BG)
    .border({ width: { top: 0.5 }, color: HAIRLINE })

    Column({ space: 12 }) {
      Text('消息通知')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(TEXT_MAIN)
      Text('接收锁屏提醒前，请确认管理员已在电脑端配置通知转发服务。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor(TEXT_MUTED)
      PrimaryButton({
        label: this.pushBusy ? '正在检查通知与推送…' : '开启通知并获取推送令牌',
        description: '授权通知并获取推送令牌',
        available: !this.pushBusy,
        action: () => {
          this.enablePush()
        }
      })
      if (this.pushInfo) {
        Text(this.pushInfo)
          .fontSize(13)
          .fontColor(this.canCopyPush ? ACCENT : TEXT_ERROR)
      }
      if (this.canCopyPush) {
        Button('复制推送令牌')
          .width('100%')
          .height(44)
          .backgroundColor(SURFACE_USER)
          .fontColor(ACCENT)
          .accessibilityText('将推送令牌复制到本机剪贴板')
          .onClick(() => this.copyPush())
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(BG)
    .border({ width: { top: 0.5 }, color: HAIRLINE })

    Column({ space: 12 }) {
      Text('设备安全密钥')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(TEXT_MAIN)
      Text('T3 Connect 通过安全密钥识别这台设备。私钥由系统保护，这里只显示公钥指纹。')
        .fontSize(13)
        .lineHeight(20)
        .fontColor(TEXT_MUTED)
      Button('检查或创建设备密钥')
        .accessibilityText('检查或创建设备密钥')
        .width('100%')
        .height(44)
        .backgroundColor(CONTROL)
        .fontColor(TEXT_MAIN)
        .onClick(() => {
          this.checkDpopKey()
        })
      if (this.dpopThumbprint) {
        Text('公钥指纹  ' + this.dpopThumbprint)
          .fontSize(12)
          .fontColor(ACCENT)
          .copyOption(CopyOptions.LocalDevice)
      }
      if (this.dpopError) {
        Text(this.dpopError)
          .fontSize(12)
          .fontColor(TEXT_ERROR)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(BG)
    .border({ width: { top: 0.5 }, color: HAIRLINE })

    Button('断开连接')
      .accessibilityText('断开主机连接')
      .width('100%')
      .height(44)
      .backgroundColor(DANGER)
      .fontColor(ON_DANGER)
      .onClick(() => this.confirmDisconnect())
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 18 }) {
          DiagnosticsCard({ offline: this.offline, stream: this.isConnected ? this.connection : '未连接',
            retries: this.reconnectCount, copyDiagnostics: this.copyDiagnostics })
          if (this.isConnected) {
            this.connectedSettings()
          } else {
            Text('连接工作站后，可在这里配置通知和检查安全密钥。')
              .fontSize(15).lineHeight(22).fontColor(TEXT_MUTED)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: 640 })
        .padding(16)
        .width('100%')
      }
      .align(Alignment.Top)
      .width('100%')
      .height('100%')
      .backgroundColor(BG)
    }
    .title('设备设置')
    .onHidden(() => this.onClose())
    .backgroundColor(BG)
  }
}
