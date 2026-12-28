import { PrimaryButton } from './PrimaryButton'
import { Answer, buildAnswers, InputRequest, Question, QuestionOption, canAnswer } from '../T3'
import { SURFACE, SURFACE_USER, PENDING, ACCENT, TEXT_MAIN, TEXT_MUTED, TEXT_WARN,
  OUTLINE, HAIRLINE } from './Theme'

@Component
export struct QuestionCard {
  @Require request: InputRequest = { requestId: '', questions: [], live: false }
  @Prop busy: boolean = false
  @State selected: number[][] = []
  @State custom: string[] = []
  @Require answer: (values: Answer[]) => void = () => {}

  aboutToAppear(): void {
    if (!canAnswer(this.request)) {
      return
    }
    this.selected = this.request.questions.map((q: Question): number[] => {
      const initial = q.options.findIndex((o: QuestionOption) => (o.value ?? o.label) === q.initialAnswer)
      return initial < 0 ? [] : [initial]
    })
    this.custom = this.request.questions.map((q: Question, i: number) =>
      !this.selected[i].length && this.allowsCustom(q) ? q.initialAnswer ?? '' : '')
  }

  private allowsCustom(q: Question): boolean {
    return q.allowCustomAnswer !== false && !(q.multiSelect && q.required && q.minSelections !== undefined)
  }

  private checked(i: number, index: number): boolean {
    return this.selected[i]?.includes(index) ?? false
  }

  private selectOption(i: number, index: number): void {
    const q = this.request.questions[i]
    if (this.checked(i, index) && (q.multiSelect || q.required === false)) {
      this.selected[i] = this.selected[i].filter((n: number) => n !== index)
    } else {
      this.selected[i] = q.multiSelect ? this.selected[i].concat(index) : [index]
    }
    this.custom[i] = ''
  }

  private editAnswer(i: number, text: string): void {
    this.selected[i] = []
    this.custom[i] = text
  }

  private answers(): Answer[] {
    return this.request.questions.map((q: Question, i: number): Answer => {
      const selected = this.selected[i].map((n: number) => q.options[n].value ?? q.options[n].label)
      if (q.multiSelect && !this.custom[i].trim()) {
        return selected
      }
      return selected[0] ?? this.custom[i]
    })
  }

  private ready(): boolean {
    try {
      buildAnswers(this.request, this.answers())
      return true
    } catch {
      return false
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Row().width(6).height(6).borderRadius(3).backgroundColor(PENDING).accessibilityLevel('no')
        Text('等待你的选择').fontColor(TEXT_MAIN).fontSize(16).fontWeight(FontWeight.Bold)
      }
      if (canAnswer(this.request)) {
        ForEach(this.request.questions, (q: Question, i: number) => {
          Text(q.header).fontColor(TEXT_MUTED).fontSize(13)
          Text(q.question).fontColor(TEXT_MAIN).fontSize(16).lineHeight(25).copyOption(CopyOptions.LocalDevice)
          if (q.multiSelect) {
            Text('可多选 · 已选 ' + this.selected[i].length +
              (q.minSelections ? ' · 至少选 ' + q.minSelections + ' 项' : '') + (q.required ? ' · 必填' : ' · 可不选'))
              .fontSize(13).fontColor(TEXT_MUTED)
          }
          ForEach(q.options, (option: QuestionOption, index: number) => {
            Row({ space: 10 }) {
              Text(q.multiSelect ? (this.checked(i, index) ? '☑' : '☐') : (this.checked(i, index) ? '●' : '○'))
                .fontSize(18).fontColor(this.checked(i, index) ? ACCENT : TEXT_MUTED)
              Column({ space: 4 }) {
                Text(option.label).fontColor(TEXT_MAIN).fontSize(15).fontWeight(FontWeight.Medium)
                if (option.description) {
                  Text(option.description).fontColor(TEXT_MUTED).fontSize(13).lineHeight(19)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .constraintSize({ minHeight: 48 }).padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(this.checked(i, index) ? SURFACE_USER : SURFACE)
            .border({ width: 1.5, radius: 12, color: this.checked(i, index) ? ACCENT : OUTLINE })
            .accessibilityGroup(true)
            .accessibilityText(option.label)
            .accessibilityDescription(option.description)
            .accessibilitySelected(this.checked(i, index))
            .enabled(!this.busy)
            .onClick(() => this.selectOption(i, index))
          })
          if (this.allowsCustom(q)) {
            TextArea({ text: this.custom[i], placeholder: q.multiSelect ? '或输入自定义回答（替代勾选）' : '输入回答…' })
              .accessibilityText(q.question)
              .fontColor(TEXT_MAIN)
              .backgroundColor(SURFACE)
              .placeholderColor(TEXT_MUTED)
              .constraintSize({ minHeight: 48 })
              .border({ width: 1.5, radius: 12, color: this.custom[i].trim() ? ACCENT : OUTLINE })
              .maxLines(5)
              .enabled(!this.busy)
              .onChange((v: string) => this.editAnswer(i, v))
          }
        })
        PrimaryButton({
          label: '提交回答',
          available: !this.busy && this.ready(),
          action: () => this.answer(this.answers())
        })
      } else {
        Text('此问题包含暂不支持的选项或回复方式，请在电脑端打开并回复。').fontColor(TEXT_WARN).fontSize(14)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(SURFACE)
    .border({ width: 0.5, radius: 18, color: HAIRLINE })
    .shadow({ radius: 8, offsetY: 2, color: '#0C000000' })
  }
}
