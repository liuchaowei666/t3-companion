import { ACCENT, ON_ACCENT, CONTROL, TEXT_MUTED, OUTLINE, TEXT_MAIN } from './Theme'

@Component
export struct PrimaryButton {
  @Prop label: string = ''
  @Prop description: string = ''
  @Prop available: boolean = false
  @Prop compactWidth: number = 0
  @Prop outlined: boolean = false
  @Require action: () => void = () => {}

  build() {
    Stack() {
      Button(this.label, { type: ButtonType.Normal })
        .width('100%').height('100%').borderRadius(26)
        .backgroundColor(this.outlined ? Color.Transparent : ACCENT)
        .border({ width: this.outlined ? 1 : 0, color: OUTLINE, radius: 26 })
        .fontColor(this.outlined ? TEXT_MAIN : ON_ACCENT)
        .fontSize(this.compactWidth ? 14 : 16).fontWeight(FontWeight.Medium)
        .padding({ left: 8, right: 8 })
        .accessibilityText(this.description || this.label)
        .enabled(this.available)
        .onClick(() => this.action())
      if (!this.available) {
        // ArkUI fades disabled Button content. Keep the native control for
        // input and accessibility, and paint its label at the theme contrast.
        Text(this.label).width('100%').height('100%').borderRadius(26)
          .fontSize(this.compactWidth ? 14 : 16).fontWeight(FontWeight.Medium)
          .textAlign(TextAlign.Center).fontColor(TEXT_MUTED).backgroundColor(CONTROL)
          .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.compactWidth || '100%').height(this.compactWidth ? 44 : 50)
  }
}
