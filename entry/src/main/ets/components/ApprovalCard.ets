import { PrimaryButton } from './PrimaryButton'
import { Approval, canChoose } from '../T3'
import { BG, SURFACE, PENDING, TEXT_MAIN, TEXT_MUTED, TEXT_WARN, HAIRLINE } from './Theme'

@Component
export struct ApprovalCard {
  @Require request: Approval = { type: '', requestId: '', requestKind: '' }
  @Prop busy: boolean = false
  @Require decide: (decision: string) => void = () => {}

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Row().width(6).height(6).borderRadius(3).backgroundColor(PENDING).accessibilityLevel('no')
        Text(this.request.requestKind === 'command' || this.request.requestKind === 'command_execution' ?
          '请求执行命令' : '待审批 · ' + this.request.requestKind)
          .fontColor(TEXT_MAIN).fontSize(16).fontWeight(FontWeight.Bold)
      }
      Text(this.request.prompt || '请在电脑上核对完整请求')
        .fontSize(14).fontFamily('monospace')
        .width('100%').padding(12).backgroundColor(BG).borderRadius(10)
        .lineHeight(22)
        .fontColor(TEXT_MAIN)
        .copyOption(CopyOptions.LocalDevice)
      if (this.request.reason) {
        Text(this.request.reason)
          .fontSize(13)
          .fontColor(TEXT_MUTED)
      }
      Row({ space: 12 }) {
        if (canChoose(this.request, 'decline')) {
          PrimaryButton({ label: '拒绝', description: '拒绝本次操作', outlined: true,
            available: !this.busy, action: () => this.decide('decline') }).layoutWeight(1)
        }
        if (canChoose(this.request, 'accept')) {
          PrimaryButton({
            label: '允许一次',
            description: '允许本次操作一次',
            available: !this.busy,
            action: () => {
              this.getUIContext().showAlertDialog({
                title: '允许本次操作？',
                message: this.request.prompt ?? '',
                primaryButton: { value: '取消', action: () => {} },
                secondaryButton: {
                  value: '确认允许',
                  action: () => {
                    this.decide('accept')
                  }
                }
              })
            }
          }).layoutWeight(1)
        } else {
          Text('需电脑端确认')
            .fontSize(13)
            .fontColor(TEXT_WARN)
        }
      }.width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(SURFACE)
    .border({ width: 0.5, radius: 18, color: HAIRLINE })
    .shadow({ radius: 8, offsetY: 2, color: '#0C000000' })
  }
}
