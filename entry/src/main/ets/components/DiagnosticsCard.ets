import { bundleManager } from '@kit.AbilityKit'
import { supportsLiveView } from '../LiveViewBridge'
import { diagnosticSummary, DiagnosticSupport } from '../Diagnostics'
import { HAIRLINE, SURFACE, RUNNING, PENDING, TEXT_MAIN, TEXT_MUTED, TEXT_WARN } from './Theme'

@Component
export struct DiagnosticsCard {
  @Prop offline: boolean = false
  @Prop stream: string = '未连接'
  @Prop retries: number = 0
  @Require copyDiagnostics: (summary: string) => void = () => {}
  private support: DiagnosticSupport = {
    huks: canIUse('SystemCapability.Security.Huks.Core'),
    crypto: canIUse('SystemCapability.Security.CryptoFramework.MessageDigest'),
    net: canIUse('SystemCapability.Communication.NetManager.Core'),
    push: canIUse('SystemCapability.Push.PushService')
  }
  @State bundleName: string = '—'
  @State versionName: string = '—'

  aboutToAppear(): void {
    bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      .then((info: bundleManager.BundleInfo) => {
        this.bundleName = info.name
        this.versionName = info.versionName
      }).catch(() => {
        this.versionName = '未知'
      })
  }

  @Builder
  capability(label: string, supported: boolean) {
    Row({ space: 8 }) {
      Text(label).fontSize(15).fontColor(TEXT_MAIN).layoutWeight(1)
      Text(supported ? '支持' : '不支持').fontSize(13).fontColor(supported ? TEXT_MAIN : TEXT_MUTED)
    }
    .width('100%')
    .accessibilityGroup(true)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('诊断与版本').fontSize(16).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN).layoutWeight(1)
        Text(this.versionName).fontSize(13).fontColor(TEXT_MUTED)
      }
      .width('100%')
      Text(this.bundleName).fontSize(13).fontColor(TEXT_MUTED)
      Row({ space: 8 }) {
        Row().width(6).height(6).borderRadius(3).backgroundColor(this.offline ? PENDING : RUNNING)
        Text(this.offline ? '离线' : '在线').fontColor(this.offline ? TEXT_WARN : TEXT_MAIN).fontSize(15)
        Text(this.stream === '轮询' ? '定时更新' : this.stream).fontSize(15).fontColor(TEXT_MAIN).layoutWeight(1)
        Text('重连 ' + this.retries + ' 次').fontSize(13).fontColor(TEXT_MUTED)
      }
      .width('100%')
      .padding({ top: 12, bottom: 12 })
      .border({ width: { top: 0.5, bottom: 0.5 }, color: HAIRLINE })
      this.capability('设备密钥保护', this.support.huks)
      this.capability('数据校验', this.support.crypto)
      this.capability('网络连接', this.support.net)
      this.capability('消息推送', this.support.push)
      this.capability('实况窗', supportsLiveView())
      Text('支持表示系统提供接口。推送需单独配置，实况窗还需华为审批和系统授权。').fontSize(12).fontColor(TEXT_MUTED).lineHeight(18)
      Button('复制诊断摘要').width('100%').height(44).fontSize(15)
        .backgroundColor(Color.Transparent).fontColor(TEXT_MAIN)
        .border({ width: 0.5, color: HAIRLINE, radius: 22 })
        .onClick(() => this.copyDiagnostics(diagnosticSummary(this.bundleName, this.versionName,
          this.offline, this.stream, this.retries, this.support)))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(SURFACE)
    .border({ width: 0.5, radius: 18, color: HAIRLINE })
  }
}
