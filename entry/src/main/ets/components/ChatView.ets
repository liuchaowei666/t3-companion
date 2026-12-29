import { PrimaryButton } from './PrimaryButton'
import { ComposerSettings } from './ComposerSettings'
import { Activity, Answer, Approval, InputRequest, ModelSelection, ThreadSetting } from '../T3'
import { ChatDensity, DRAFT_LIMIT } from '../Storage'
import { LiveState } from '../LiveUpdates'
import { MessageRow } from '../MessageWindow'
import { ChatTimeline } from '../ChatTimeline'
import { connectionDescription, isSyncError, latestAction } from '../ChatLabels'
import { LoadingRows } from './LoadingRows'
import { ApprovalCard } from './ApprovalCard'
import { QuestionCard } from './QuestionCard'
import { MarkdownView } from './MarkdownView'
import { OfflinePill } from './OfflinePill'
import { BG, CLEAR_BG, SURFACE, SURFACE_USER, SURFACE_WARN, ACCENT, TEXT_MAIN, TEXT_MUTED,
  TEXT_WARN, TEXT_ERROR, CONTROL, GLASS, RUNNING, PENDING, ON_ACCENT, HAIRLINE, OUTLINE } from './Theme'

@Component
export struct ChatView {
  @Link timeline: ChatTimeline
  @Link activity: Activity
  @Link models: ModelSelection[]
  @Prop model: ModelSelection | undefined = undefined
  @Prop runtime: string = ''
  @Prop interaction: string = ''
  @State expandedFor: string = ''
  @Require changeSetting: (id: string, setting: ThreadSetting) => void = () => {}
  @Require copyFilename: (name: string) => void = () => {}
  @Link approvals: Approval[]
  @Link inputs: InputRequest[]
  @Link chatRefreshing: boolean
  @Link draft: string
  @Prop threadId: string = ''
  @Prop threadTitle: string = ''
  @Prop reading: boolean = false
  @Prop status: string = ''
  @Prop subagents: string = ''
  @Prop running: boolean = false
  @Prop runId: string = ''
  @State confirmingStop: boolean = false
  @Prop busy: boolean = false
  @Prop sending: boolean = false
  @Prop unconfirmed: boolean = false
  @Prop error: string = ''
  @Prop offline: boolean = false
  @Prop connection: LiveState = '轮询'
  @Prop chatDensity: ChatDensity = 'comfortable'
  @Prop hasOtherPending: boolean = false
  @Require refresh: () => void = () => {}
  @State headerHeight: number = 64
  @State footerHeight: number = 126
  @Require popChat: () => void = () => {}
  @Require leaveChat: () => void = () => {}
  @Require toggleDensity: () => void = () => {}
  @Require copyThreadId: () => void = () => {}
  @Require copyCode: (text: string) => void = () => {}
  @Require copyLink: (text: string) => void = () => {}
  @Require threadAction: (id: string) => (() => void) | undefined = () => undefined
  @Require stopRun: (id: string, run: string) => void = () => {}
  @Require editDraft: (value: string) => void = () => {}
  @Require copyMessage: (text: string) => void = () => {}
  @Require copied: (message: string) => void = () => {}
  @Require sendMessage: () => void = () => {}
  @Require retryMessage: () => void = () => {}
  @Require discardMessage: () => void = () => {}
  @Require decide: (item: Approval, decision: string, owner: string) => void = () => {}
  @Require answer: (input: InputRequest, values: Answer[], owner: string) => void = () => {}

  private confirmStop(): void {
    if (this.busy || this.offline || !this.running || this.confirmingStop) {
      return
    }
    const id = this.threadId
    const run = this.runId
    this.confirmingStop = true
    this.getUIContext().showAlertDialog({
      title: '停止运行？',
      message: '当前会话和正在执行的子任务都将停止。',
      cancel: () => { this.confirmingStop = false },
      primaryButton: { value: '取消', action: () => { this.confirmingStop = false } },
      secondaryButton: { value: '停止运行', action: () => {
        const confirmed = this.confirmingStop
        this.confirmingStop = false
        if (confirmed && this.running && !this.busy && !this.offline && id === this.threadId && run === this.runId) {
          this.stopRun(id, run)
        }
      } }
    })
  }

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus()
    } catch {
      // Keyboard dismissal is best-effort when the page is tearing down.
    }
  }

  // Capture the originating thread when creating each keyed request card.
  @Builder
  approvalCard(a: Approval, owner: string) {
    ApprovalCard({
      request: a,
      busy: this.busy,
      decide: (decision: string) => this.decide(a, decision, owner)
    })
  }

  @Builder
  inputCard(input: InputRequest, owner: string) {
    QuestionCard({
      request: input,
      busy: this.busy,
      answer: (values: Answer[]) => {
        this.answer(input, values, owner)
      }
    })
  }

  @Builder
  searchControl(label: string, description: string, requiresMatch: boolean, action: () => void) {
    Button(label)
      .width(44).height(44).padding(0).fontSize(18)
      .fontColor(ACCENT).backgroundColor(SURFACE)
      .accessibilityText(description)
      // Builder arguments are passed by value. Read the live count here.
      .enabled(!requiresMatch || this.timeline.selection.count > 0)
      .onClick(action)
  }

  @Builder
  messageSearchBar() {
    Row({ space: 4 }) {
      Search({ placeholder: '搜索消息', value: this.timeline.searchText })
        .height(44).accessibilityText('搜索当前会话消息').border({ width: 1, color: OUTLINE, radius: 22 })
        .fontColor(TEXT_MAIN).placeholderColor(TEXT_MUTED).backgroundColor(SURFACE)
        .layoutWeight(1)
        .onChange((value: string) => this.timeline.searchMessages(value))
        .onSubmit(() => this.timeline.showMatch(this.timeline.selection.position))
      Text(this.timeline.selection.position + ' / ' + this.timeline.selection.count)
        .fontSize(13).fontColor(TEXT_MUTED)
      this.searchControl('‹', '上一条匹配', true,
        () => this.timeline.showMatch(this.timeline.selection.position - 2))
      this.searchControl('›', '下一条匹配', true,
        () => this.timeline.showMatch(this.timeline.selection.position))
      this.searchControl('×', '关闭消息搜索', false, () => this.timeline.closeSearch())
    }
    .width('100%')
    .padding({ left: 16, right: 16 })
  }

  @Builder
  chatTitle() {
    Column({ space: 2 }) {
      Text(this.threadTitle || '会话').fontSize(17).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: 6 }) {
        Row().width(6).height(6).borderRadius(3).accessibilityLevel('no')
          .backgroundColor(this.approvals.length || this.inputs.length ? PENDING : (this.running ? RUNNING : TEXT_MUTED))
        Text([this.status, this.subagents, this.model?.model ?? ''].filter((label: string) => !!label).join(' · '))
        .fontSize(12).fontColor(TEXT_MUTED).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).height(56).justifyContent(FlexAlign.Center)
  }

  @Builder
  chatActions() {
    Row({ space: 8 }) {
      if (this.offline) {
        OfflinePill()
      } else {
        Text(this.connection)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(TEXT_MUTED)
          .accessibilityText(connectionDescription(this.connection))
      }
      Button() {
        Row({ space: 4 }) {
          Row().width(4).height(4).borderRadius(2).backgroundColor(ACCENT)
          Row().width(4).height(4).borderRadius(2).backgroundColor(ACCENT)
          Row().width(4).height(4).borderRadius(2).backgroundColor(ACCENT)
        }
      }
        .width(44).height(44).padding(0).margin({ left: 4 })
        .backgroundColor(Color.Transparent)
        .accessibilityText('更多会话操作')
        .bindMenu([
          { value: this.timeline.searchOpen ? '关闭消息搜索' : '搜索消息', action: () => {
            if (this.timeline.searchOpen) {
              this.timeline.closeSearch()
            } else {
              this.timeline.searchOpen = true
            }
          } },
          { value: '刷新当前会话', action: () => { this.refresh() } },
          { value: '复制会话 ID', action: () => { this.copyThreadId() } },
          { value: this.chatDensity === 'compact' ? '切换为舒适间距' : '切换为紧凑间距', action: () => {
            this.toggleDensity()
            this.timeline.followLatest(false)
          } }
        ])
    }
    .height(56).margin({ right: 12 })
  }

  @Builder
  activityCard() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text('执行活动').fontSize(12).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN)
        Text('命令 ' + this.activity.counts[0] + ' · 工具 ' + this.activity.counts[1] +
          ' · 文件 ' + this.activity.counts[2] + ' · 推理 ' + this.activity.counts[3])
          .fontSize(12).fontColor(TEXT_MUTED).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.expandedFor === this.threadId ? '▴' : '▾').fontSize(13).fontColor(TEXT_MUTED)
      }.width('100%')
      .constraintSize({ minHeight: 44 })
      .accessibilityGroup(true)
      .accessibilityText('执行活动，' + (this.expandedFor === this.threadId ? '已展开' : '已收起'))
      .accessibilityDescription(this.expandedFor === this.threadId ? '双击收起执行活动' : '双击展开执行活动')
      .onClick(() => { this.expandedFor = this.expandedFor === this.threadId ? '' : this.threadId })
      if (this.expandedFor === this.threadId) {
        ForEach(this.activity.recent, (item: string) => {
          Text(item).fontSize(12).fontColor(TEXT_MUTED).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }, (item: string, i: number) => i + ':' + item)
      }
    }
    .width('100%').padding({ left: 4, right: 4, top: 2, bottom: this.expandedFor === this.threadId ? 6 : 2 })
    .alignItems(HorizontalAlign.Start)
    .border({ width: { top: 0.5 }, color: HAIRLINE })
  }

  private handleBack(): boolean {
    if (this.timeline.searchOpen) {
      this.timeline.closeSearch()
      return true
    }
    if (this.sending || this.unconfirmed) {
      return true
    }
    this.leaveChat()
    return false
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Refresh({ refreshing: $$this.chatRefreshing }) {
          List({ space: this.chatDensity === 'compact' ? 6 : 12, scroller: this.timeline.scroll }) {
            if (!this.timeline.messages.length && !this.approvals.length && !this.inputs.length &&
              !this.activity.recent.length && !this.activity.failure && !this.activity.secrets && !this.hasOtherPending) {
              ListItem() {
                if (this.reading && !this.timeline.loaded) {
                  LoadingRows()
                } else if (!this.error) {
                  Text('还没有消息，在下方发送第一条').fontSize(15).fontColor(TEXT_MUTED)
                    .width('100%').textAlign(TextAlign.Center).padding({ top: 56, bottom: 24 })
                }
              }
            }
            if (this.timeline.hasEarlier) {
              ListItem() {
                Button('加载更早消息').height(44)
                  .width('100%')
                  .fontColor(ACCENT)
                  .backgroundColor(SURFACE)
                  .onClick(() => {
                    this.timeline.loadEarlier()
                  })
              }
            }
            ForEach(this.timeline.messages, (m: MessageRow) => {
              ListItem() {
                Column({ space: 10 }) {
                  if (m.dayLabel) {
                    Text(m.dayLabel)
                      .fontSize(12)
                      .fontColor(TEXT_MUTED)
                      .padding({ top: 6, bottom: 2 })
                  }
                  MarkdownView({
                    message: m,
                    chatDensity: this.chatDensity,
                    matched: this.timeline.selection.count > 0 && this.timeline.selection.id === m.id,
                    copyLocal: (text: string) => this.copyCode(text),
                    copyLink: (text: string) => this.copyLink(text),
                    threadAction: this.threadAction,
                    copyMessage: (text: string) => this.copyMessage(text),
                    copyFilename: (name: string) => this.copyFilename(name),
                    copied: (message: string) => this.copied(message)
                  })
                }
                .width('100%')
              }
            }, (m: MessageRow) => m.key)

            if (this.activity.recent.length) {
              ListItem() {
                this.activityCard()
              }
            }
            if (this.activity.failure) {
              ListItem() {
                Text(this.activity.failure).fontColor(TEXT_ERROR).fontWeight(FontWeight.Medium)
                  .fontSize(15).padding(14).width('100%').backgroundColor(SURFACE_WARN)
                  .border({ width: 1, color: TEXT_ERROR, radius: 12 })
              }
            }
            if (this.activity.secrets) {
              ListItem() {
                Text('有 ' + this.activity.secrets + ' 项敏感信息请求，请在电脑端安全填写。请勿发送到聊天中。')
                  .fontSize(14).lineHeight(21).fontColor(TEXT_WARN).padding(12).width('100%')
                  .backgroundColor(SURFACE_WARN).borderRadius(12)
              }
            }
            ForEach(this.approvals, (a: Approval) => {
              ListItem() {
                this.approvalCard(a, this.threadId)
              }
            }, (a: Approval) => JSON.stringify([this.threadId, a]))

            ForEach(this.inputs, (input: InputRequest) => {
              ListItem() {
                this.inputCard(input, this.threadId)
              }
            }, (input: InputRequest) => JSON.stringify([this.threadId, input]))
          }
          .maintainVisibleContentPosition(true)
          .onAppear(() => {
            this.timeline.chatMounted = true
            this.timeline.followLatest(false)
          })
          .onAreaChange((before: Area, after: Area) => {
            // The jump controls and keyboard can shrink a pinned viewport.
            if (before.height !== after.height) {
              this.timeline.resized()
            }
          })
          .onDisAppear(() => {
            this.timeline.chatMounted = false
          })
          .width('100%')
          .height('100%')
          .padding({ left: 18, right: 18 })
          .contentStartOffset(this.headerHeight + 12)
          .contentEndOffset(this.footerHeight + 24)
          .edgeEffect(EdgeEffect.Spring)
          .onReachEnd(() => {
            if (!this.timeline.selection.count) {
              this.timeline.atEnd = true
            }
          })
          .onScrollIndex((first: number) => {
            this.timeline.showTop = first > 0
          })
          .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
            this.timeline.trackScroll(offset, source)
          })
          .onScrollStop(() => {
            if (this.timeline.chatMounted && !this.timeline.selection.count && this.timeline.scroll.isAtEnd()) {
              this.timeline.atEnd = true
            }
          })
        }
        .width('100%').height('100%')
        .onRefreshing(() => {
          this.refresh()
        })

        Column() {
          Row() {
            Button() {
              Text('‹').fontSize(30).fontColor(TEXT_MAIN)
            }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('返回').onClick(() => {
              if (!this.handleBack()) {
                this.popChat()
              }
            })
            this.chatTitle()
            this.chatActions()
          }.width('100%').height(64)
          if (this.timeline.searchOpen) {
            this.messageSearchBar()
          }
          if (this.error) {
            Row({ space: 8 }) {
              Text(this.error)
                .fontColor(TEXT_ERROR)
                .fontSize(13)
                .lineHeight(19)
                .layoutWeight(1)
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (isSyncError(this.error)) {
                Button('重试')
                  .height(44).fontSize(13).fontColor(ACCENT).backgroundColor(SURFACE)
                  .accessibilityText('重试同步当前会话')
                  .enabled(!this.busy && !this.offline)
                  .onClick(() => this.refresh())
              }
            }
            .width('calc(100% - 32vp)')
            .padding({ left: 12, right: 8, top: 6, bottom: 6 })
            .backgroundColor(SURFACE_WARN)
            .border({ width: 0.5, color: OUTLINE, radius: 12 })
          }

          if (this.hasOtherPending) {
            Text('还有待处理的请求，请在电脑端查看')
              .fontSize(13)
              .fontColor(TEXT_WARN)
              .width('100%')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .backgroundColor(SURFACE_WARN)
          }

        }
        .position({ x: 0, y: 0 }).width('100%').backgroundColor(GLASS)
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: { bottom: 0.5 }, color: HAIRLINE })
        .onAreaChange((_old: Area, area: Area) => { this.headerHeight = Number(area.height) })

        Row().width('100%').height(62)
          .linearGradient({ angle: 180, colors: [[CLEAR_BG, 0], [BG, 0.74]] })
          .hitTestBehavior(HitTestMode.None)
        Column({ space: 6 }) {
          if ((this.timeline.showTop && !this.timeline.atEnd) || !this.timeline.atEnd || this.approvals.length + this.inputs.length > 0) {
            Row({ space: 8 }) {
              if (this.timeline.showTop && !this.timeline.atEnd) {
                Button('回到顶部')
                  .fontSize(13)
                  .height(44)
                  .backgroundColor(GLASS).backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                  .border({ width: 0.5, color: HAIRLINE, radius: 22 })
                  .shadow({ radius: 10, color: '#16000000', offsetY: 3 })
                  .fontColor(ACCENT)
                  .accessibilityText('回到已加载消息顶部')
                  .onClick(() => this.timeline.jumpToTop())
              }
              if (!this.timeline.atEnd || this.approvals.length + this.inputs.length > 0) {
                Button(latestAction(this.inputs.length, this.approvals.length))
                  .fontSize(13)
                  .accessibilityText(latestAction(this.inputs.length, this.approvals.length, false))
                  .height(44)
                  .backgroundColor(GLASS).backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                  .border({ width: 0.5, color: HAIRLINE, radius: 22 })
                  .shadow({ radius: 10, color: '#16000000', offsetY: 3 })
                  .fontColor(this.approvals.length + this.inputs.length > 0 ? TEXT_WARN : ACCENT)
                  .onClick(() => this.timeline.jumpToLatest())
              }
            }
          }

          if (this.unconfirmed) {
            Row({ space: 6 }) {
              Text('上一条消息未确认').fontSize(14).fontColor(TEXT_WARN).layoutWeight(1)
              PrimaryButton({
                label: '重试',
                compactWidth: 64,
                available: !this.busy && !this.offline,
                action: () => this.retryMessage()
              })
              Button('丢弃').height(44).fontSize(14).backgroundColor(CONTROL).fontColor(TEXT_MAIN)
                .enabled(!this.busy).onClick(() => this.discardMessage())
            }
            .backgroundColor(SURFACE_WARN).width('100%')
            .padding({ left: 16, right: 16, top: 6, bottom: 6 })
          }
          Column() {
            Row({ space: 8 }) {
              TextArea({ text: this.draft, placeholder: '发送消息…' })
                .accessibilityText('消息内容')
                .layoutWeight(1)
                .fontSize(16).lineHeight(24).maxLines(4)
                .constraintSize({ minHeight: 44 })
                .maxLength(DRAFT_LIMIT)
                .fontColor(TEXT_MAIN)
                .placeholderColor(TEXT_MUTED)
                .backgroundColor(Color.Transparent)
                .borderRadius(12)
                .enterKeyType(EnterKeyType.Send)
                .enabled(!this.busy)
                .onChange((v: string) => {
                  this.editDraft(v)
                })
                .onSubmit(() => {
                  if (!this.busy && !this.unconfirmed && this.draft.trim()) {
                    this.sendMessage()
                    this.dismissKeyboard()
                  }
                })

            }.width('100%')
            Row({ space: 12 }) {
              ComposerSettings({
                threadId: this.threadId, runtime: this.runtime, interaction: this.interaction,
                model: this.model, models: this.models, disabled: this.busy || this.offline,
                change: (id: string, setting: ThreadSetting) => this.changeSetting(id, setting)
              }).layoutWeight(1)
              if (this.running) {
                Button({ type: ButtonType.Circle }) {
                  Row().width(13).height(13).borderRadius(2).backgroundColor(ON_ACCENT)
                }
                .width(44).height(44).backgroundColor(ACCENT).accessibilityText('运行中，停止运行')
                .enabled(!this.busy && !this.offline && !this.confirmingStop).onClick(() => this.confirmStop())
              }
              if (!this.running || this.draft.trim()) {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.arrow_up')).fontSize(21).fontColor([ON_ACCENT])
                }
                .width(44).height(44).backgroundColor(ACCENT)
                .accessibilityText(this.busy ? '正在提交' : '发送消息')
                .enabled(!this.busy && !this.unconfirmed && !!this.draft.trim())
                .onClick(() => {
                  this.sendMessage()
                  this.dismissKeyboard()
                })
              }
            }.width('100%')
          }
          .width('calc(100% - 28vp)').padding(8).backgroundColor(GLASS)
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: 0.5, color: OUTLINE, radius: 22 })
          .shadow({ radius: 12, color: '#12000000', offsetY: 3 })
        }
        .width('100%').padding({ bottom: 16 })
        .onAreaChange((_old: Area, area: Area) => {
          if (this.footerHeight !== Number(area.height)) {
            this.footerHeight = Number(area.height)
            this.timeline.resized()
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(BG)
    }
    .hideTitleBar(true)
    .backgroundColor(BG)
    .onBackPressed(() => this.handleBack())
  }
}
