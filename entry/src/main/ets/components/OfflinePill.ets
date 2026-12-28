import { SURFACE_WARN, TEXT_WARN } from './Theme'

@Component
export struct OfflinePill {
  build() {
    Text('● 离线')
      .fontSize(12).fontWeight(FontWeight.Medium)
      .fontColor(TEXT_WARN)
      .backgroundColor(SURFACE_WARN)
      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
      .borderRadius(16)
      .accessibilityText('网络离线，恢复后自动更新')
  }
}
