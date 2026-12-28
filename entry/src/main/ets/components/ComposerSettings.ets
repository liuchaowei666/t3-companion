import { LengthMetrics } from '@kit.ArkUI'
import { ModelSelection, ThreadSetting, RUNTIME_MODES, INTERACTION_MODES, modelEffort, withEffort } from '../T3'
import { effortLabel, modeLabel } from '../ComposerLabels'
import { SURFACE, SURFACE_USER, ACCENT, TEXT_MAIN, TEXT_MUTED } from './Theme'

@Component
export struct ComposerSettings {
  @Prop threadId: string = ''
  @Prop runtime: string = ''
  @Prop interaction: string = ''
  @Prop model: ModelSelection | undefined = undefined
  @Prop models: ModelSelection[] = []
  @Prop disabled: boolean = false
  @Require change: (id: string, setting: ThreadSetting) => void = () => {}
  @State showing: boolean = false
  private owner: string = ''
  private original: string = ''

  private snapshot(): string {
    return JSON.stringify([this.runtime, this.interaction, this.model])
  }

  private apply(setting: ThreadSetting): void {
    this.showing = false
    if (this.owner === this.threadId && this.original === this.snapshot() && !this.disabled) {
      this.change(this.owner, setting)
    }
  }

  private changeMode(mode: string): void {
    if (mode !== 'full-access') {
      this.apply({ runtimeMode: mode })
      return
    }
    this.getUIContext().showAlertDialog({
      title: '允许完全访问？',
      message: '此会话可直接执行命令和修改文件，无需逐次审批。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '完全访问', action: () => this.apply({ runtimeMode: mode }) }
    })
  }

  private sameModel(model: ModelSelection): boolean {
    return model.instanceId === this.model?.instanceId && model.model === this.model?.model
  }

  private efforts(): string[] {
    const levels = new Set<string>(['', modelEffort(this.model)])
    if (this.model?.instanceId === 'codex') {
      for (const level of ['low', 'medium', 'high', 'xhigh']) {
        levels.add(level)
      }
    }
    for (const model of this.models) {
      if (this.sameModel(model)) {
        levels.add(modelEffort(model))
      }
    }
    return Array.from(levels)
  }

  private changeEffort(level: string): void {
    if (this.model) {
      const example = this.models.find((m: ModelSelection) => this.sameModel(m) && modelEffort(m) === level)
      this.apply({ modelSelection: withEffort(this.model, level, example) })
    }
  }

  private distinctModels(): ModelSelection[] {
    const seen = new Set<string>()
    const result: ModelSelection[] = []
    if (this.model) {
      result.push(this.model)
    }
    for (const model of this.models) {
      const key = JSON.stringify([model.instanceId, model.model])
      if (!this.sameModel(model) && !seen.has(key)) {
        seen.add(key)
        result.push(model)
      }
    }
    return result
  }

  @Builder
  choice(label: string, selected: boolean, action: () => void) {
    Row({ space: 8 }) {
      Text(label).fontSize(15).fontColor(selected ? ACCENT : TEXT_MAIN).layoutWeight(1)
      if (selected) {
        Text('✓').fontColor(ACCENT)
      }
    }
    .width('100%').constraintSize({ minHeight: 44 }).padding(12).borderRadius(10).backgroundColor(selected ? SURFACE_USER : SURFACE)
    .accessibilityGroup(true).accessibilitySelected(selected).enabled(!selected && !this.disabled).onClick(action)
  }

  @Builder
  picker() {
    Scroll() {
      Column({ space: 6 }) {
        Text('会话设置').fontWeight(FontWeight.Bold).fontSize(20).fontColor(TEXT_MAIN)
        Text('运行权限').fontSize(13).fontColor(TEXT_MUTED).margin({ top: 10 })
        ForEach(RUNTIME_MODES, (mode: string) => {
          this.choice(modeLabel(mode), this.runtime === mode, () => this.changeMode(mode))
        })
        Text('交互模式').fontSize(13).fontColor(TEXT_MUTED).margin({ top: 10 })
        ForEach(INTERACTION_MODES, (mode: string) => {
          this.choice(modeLabel(mode), this.interaction === mode, () => this.apply({ interactionMode: mode }))
        })
        if (this.model && this.efforts().length > 1) {
          Text('推理强度').fontSize(13).fontColor(TEXT_MUTED).margin({ top: 10 })
          ForEach(this.efforts(), (level: string) => {
            this.choice(effortLabel(level), modelEffort(this.model) === level, () => this.changeEffort(level))
          })
        }
        if (this.model && this.efforts().length === 1) {
          Text('此模型暂无可用的推理强度选项').fontSize(13).fontColor(TEXT_MUTED).margin({ top: 10 })
        }
        Text('模型 · 项目默认及最近使用').fontSize(13).fontColor(TEXT_MUTED).margin({ top: 10 })
        ForEach(this.distinctModels(), (m: ModelSelection) => {
          this.choice(m.model + ' · ' + m.instanceId, this.sameModel(m), () => this.apply({ modelSelection: m }))
        })
      }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
    }.width('100%')
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
      space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(4) } }) {
      Text((this.model?.model || '模型') + ' ▾')
        .fontSize(13).fontColor(TEXT_MAIN).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 142 }).padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .backgroundColor(SURFACE_USER).borderRadius(16).flexShrink(0)
      Text((this.interaction === 'plan' ? '计划 · ' : '') + modeLabel(this.runtime) + ' ▾').fontSize(13).fontColor(TEXT_MAIN)
        .constraintSize({ maxWidth: '100%' }).padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .backgroundColor(SURFACE_USER).borderRadius(16).flexShrink(0)
    }
    .width('100%').constraintSize({ minHeight: 44 })
    .accessibilityText((this.model?.model || '模型') + ' · ' + effortLabel(modelEffort(this.model)) +
      '，交互：' + modeLabel(this.interaction) + '，权限：' + modeLabel(this.runtime))
    .accessibilityGroup(true).accessibilityDescription('修改模型、推理强度、交互模式和运行权限')
    .enabled(!this.disabled)
    .onClick(() => {
      this.owner = this.threadId
      this.original = this.snapshot()
      this.showing = true
    })
    .bindSheet($$this.showing, this.picker(), { height: SheetSize.LARGE, showClose: true })
  }
}
