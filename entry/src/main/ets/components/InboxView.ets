import { OfflinePill } from './OfflinePill'
import { PrimaryButton } from './PrimaryButton'
import { ComponentContent, UIContext } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { Thread, Inbox, Project, formatThreadStatus, subagentLabel, isSettled, isRunning } from '../T3'
import { formatRelativeTime, isSyncError, tabCount } from '../ChatLabels'
import { LoadingRows } from './LoadingRows'
import { InboxSort, DRAFT_LIMIT } from '../Storage'
import { BG, SURFACE, SURFACE_USER, ACCENT, TEXT_MAIN, TEXT_MUTED,
  ON_ACCENT, TEXT_ERROR, PENDING, RUNNING, ERROR_DOT, GLASS, SECONDARY_TEXT, SURFACE_WARN, HAIRLINE, OUTLINE } from './Theme'

@Builder
function emptyDetail() {
  Column({ space: 8 }) {
    Text('选择会话')
      .fontSize(22).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN)
    Text('从左侧列表打开会话，查看消息和待处理请求。')
      .fontSize(15).lineHeight(23).fontColor(TEXT_MUTED)
      .textAlign(TextAlign.Center).constraintSize({ maxWidth: 320 })
  }
  .padding(24)
  .width('100%')
  .height('100%')
  .justifyContent(FlexAlign.Center)
  .backgroundColor(BG)
}

// Navigation owns the empty pane, so it never adds a route or a back step.
export class InboxNavigation implements AttributeModifier<NavigationAttribute> {
  private placeholder?: ComponentContent<Object>

  constructor(context: UIContext) {
    if (deviceInfo.sdkApiVersion >= 20) {
      this.placeholder = new ComponentContent<Object>(context, wrapBuilder(emptyDetail))
    }
  }

  applyNormalAttribute(navigation: NavigationAttribute): void {
    if (deviceInfo.sdkApiVersion >= 20) {
      if (this.placeholder) {
        navigation.splitPlaceholder(this.placeholder)
      }
    }
  }

  dispose(): void {
    this.placeholder?.dispose()
  }
}

@Component
export struct InboxView {
  @State searchOpen: boolean = false
  @State headerHeight: number = 104
  @Prop offline: boolean = false
  @Require openSettings: () => void = () => {}
  @Link inbox: Inbox
  @Link filter: string
  @Link listRefreshing: boolean
  @Link projects: Project[]
  @Prop reading: boolean = false
  @State now: number = Date.now()
  private minuteTimer: number = -1
  @Prop disabled: boolean = false
  @State composing: boolean = false
  @State projectId: string = ''
  @State first: string = ''
  @State creating: boolean = false
  @Require createThread: (projectId: string, first: string) => Promise<boolean> = () => Promise.resolve(false)
  @Require threadAction: (thread: Thread, action: string) => void = () => {}
  @Prop query: string = ''
  @Prop inboxSort: InboxSort = 'recent'
  @Prop selectedId: string = ''
  @Prop error: string = ''
  @Require queryChanged: (value: string) => void = () => {}
  @Require toggleSort: () => void = () => {}
  @Require clearFilters: () => void = () => {}
  @Require refreshInbox: () => void = () => {}
  @Require openThread: (thread: Thread) => void = () => {}

  aboutToAppear(): void {
    this.minuteTimer = setInterval(() => { this.now = Date.now() }, 60000)
  }

  aboutToDisappear(): void {
    clearInterval(this.minuteTimer)
  }

  private filteredThreads(filter: string = this.filter): Thread[] {
    if (filter === '已归档') {
      return this.inbox.archived
    }
    return filter === '全部' ? this.inbox.all :
      (filter === '待处理' ? this.inbox.pending : this.inbox.running)
  }

  private projectName(t: Thread): string {
    return this.projects.find((p: Project) => p.id === t.projectId)?.title ?? ''
  }

  private beginCreate(): void {
    this.projectId = this.projects[0]?.id ?? ''
    this.composing = true
  }

  private async submitCreate(): Promise<void> {
    if (this.creating || this.disabled || !this.projectId) {
      return
    }
    this.creating = true
    try {
      if (await this.createThread(this.projectId, this.first)) {
        this.first = ''
        this.composing = false
      }
    } finally {
      this.creating = false
    }
  }

  private confirmDelete(t: Thread): void {
    this.getUIContext().showAlertDialog({
      title: '删除会话？',
      message: '将永久删除「' + (t.title || '未命名会话') + '」及其消息，无法撤销。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认删除', action: () => this.threadAction(t, 'delete') }
    })
  }

  @Builder
  rowActions(t: Thread) {
    Row({ space: 6 }) {
      if (this.filter === '已归档') {
        PrimaryButton({
          label: '取消归档',
          compactWidth: 96,
          available: !this.disabled,
          action: () => this.threadAction(t, 'unarchive')
        })
      } else {
        if (!isSettled(t)) {
          Button('办结').height(44).backgroundColor(SURFACE_USER).fontColor(ACCENT)
            .onClick(() => this.threadAction(t, 'settle'))
        }
        PrimaryButton({
          label: '归档',
          compactWidth: 64,
          available: !this.disabled,
          action: () => this.threadAction(t, 'archive')
        })
      }
      Button('删除').height(44).backgroundColor(SURFACE).fontColor(TEXT_ERROR)
        .onClick(() => this.confirmDelete(t))
    }
    .padding({ left: 6 })
    .enabled(!this.disabled)
  }

  @Builder
  newThreadButton() {
    Button({ type: ButtonType.Circle }) {
      Text('＋').fontSize(26).fontWeight(FontWeight.Medium).fontColor(ON_ACCENT)
    }
    .width(54).height(54).backgroundColor(ACCENT).accessibilityText('新建会话')
    .shadow({ radius: 14, offsetY: 4, color: '#24000000' })
    .enabled(!this.disabled).onClick(() => this.beginCreate())
  }

  @Builder
  icon(symbol: Resource, label: string, action: () => void) {
    Button() {
      Image(symbol).width(22).height(22)
    }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
    .accessibilityText(label).onClick(action)
  }

  @Builder
  composer() {
    Column({ space: 12 }) {
      Row() {
        Text('新建会话').fontColor(TEXT_MAIN).fontSize(18).fontWeight(FontWeight.Medium)
        Blank()
        Button('取消').height(44).fontColor(ACCENT).backgroundColor(SURFACE)
          .enabled(!this.creating).onClick(() => {
            this.first = ''
            this.composing = false
          })
      }.width('100%')
      if (this.projects.length) {
        Select(this.projects.map((p: Project): SelectOption => { return { value: p.title } }))
          .selected(this.projects.findIndex((p: Project) => p.id === this.projectId))
          .value(this.projects.find((p: Project) => p.id === this.projectId)?.title ?? '选择项目')
          .height(44).accessibilityText('选择项目').width('100%').enabled(!this.creating)
          .onSelect((index: number) => { this.projectId = this.projects[index]?.id ?? '' })
        TextArea({ text: this.first, placeholder: '第一条消息（可选）' })
          .border({ width: 1, color: OUTLINE, radius: 16 })
          .maxLines(4).maxLength(DRAFT_LIMIT).backgroundColor(SURFACE).fontColor(TEXT_MAIN)
          .enabled(!this.creating).onChange((v: string) => { this.first = v })
        PrimaryButton({
          label: this.creating ? '创建中…' : (this.first.trim() ? '创建并发送' : '创建会话'),
          available: !this.disabled && !this.creating && this.projects.some((p: Project) => p.id === this.projectId),
          action: () => { this.submitCreate() }
        })
      } else {
        Text('暂无可用项目，请先在电脑端添加项目。').fontColor(TEXT_MUTED)
        Button('刷新列表').height(44).fontColor(ON_ACCENT).backgroundColor(ACCENT).onClick(() => this.refreshInbox())
      }
    }
    .padding(16).width('100%')
  }

  @Builder
  filterChip(label: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 4 }) {
        Text(label).fontSize(13).fontWeight(FontWeight.Medium).maxLines(1)
          .minFontSize(10).maxFontSize(13).flexShrink(1)
          .fontColor(this.filter === label ? TEXT_MAIN : TEXT_MUTED)
        if (this.filteredThreads(label).length > 0) {
          Text(tabCount(this.filteredThreads(label).length)).fontFamily('monospace')
            .fontSize(11).fontColor(TEXT_MUTED).maxLines(1)
        }
      }
    }
      .height(44)
      .layoutWeight(1)
      .padding({ left: 2, right: 2 })
      .backgroundColor(Color.Transparent)
      .border({ width: { bottom: 1.5 }, color: this.filter === label ? ACCENT : Color.Transparent })
      .accessibilitySelected(this.filter === label)
      .accessibilityText(label + '，' + this.filteredThreads(label).length + ' 个会话')
      .onClick(() => {
        this.filter = label
      })
  }

  @Builder
  errorBanner() {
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
            .accessibilityText('重试同步会话列表')
            .enabled(!this.listRefreshing && !this.disabled)
            .onClick(() => this.refreshInbox())
        }
      }
      .width('calc(100% - 32vp)')
      .padding({ left: 12, right: 8, top: 6, bottom: 6 })
      .backgroundColor(SURFACE_WARN)
      .border({ width: 0.5, color: OUTLINE, radius: 12 })
    }
  }

  build() {
    Column() {
      if (this.composing) {
        this.errorBanner()
        this.composer()
      } else {
        Stack({ alignContent: Alignment.BottomEnd }) {
          this.threadList()
          Column() {
            Row() {
              Text('T3 Code').fontSize(24).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN).layoutWeight(1)
              if (this.offline) {
                OfflinePill()
              }
              Button() {
                if (this.searchOpen || this.query) {
                  Text('×').fontSize(24).fontColor(TEXT_MAIN)
                } else {
                  Image($r('app.media.search_v2')).width(22).height(22)
                }
              }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .accessibilityText(this.searchOpen || this.query ? '关闭搜索' : '搜索会话')
              .onClick(() => {
                this.searchOpen = !(this.searchOpen || this.query)
                if (this.query) {
                  this.queryChanged('')
                }
              })
              this.icon($r('app.media.refresh_v2'), '刷新会话列表', () => this.refreshInbox())
              this.icon($r('app.media.settings_v2'), '设备设置', () => this.openSettings())
            }.width('100%').height(60).padding({ left: 18, right: 6 })
            this.errorBanner()
            if (this.searchOpen || this.query) {
              Row({ space: 8 }) {
                Search({ placeholder: '搜索会话', value: this.query })
                  .height(44).accessibilityText('搜索会话').border({ width: 1, color: OUTLINE, radius: 22 })
                  .fontColor(TEXT_MAIN)
                  .placeholderColor(TEXT_MUTED)
                  .backgroundColor(SURFACE)
                  .layoutWeight(1)
                  .onChange((v: string) => {
                    this.queryChanged(v)
                  })
                Button(this.inboxSort === 'recent' ? '最近更新 ↓' : '待处理优先')
                  .height(44).fontSize(13).fontColor(TEXT_MAIN)
                  .backgroundColor(this.inboxSort === 'recent' ? SURFACE : SURFACE_USER)
                  .accessibilityText(this.inboxSort === 'recent' ? '按最近更新排序，切换为待处理优先' : '待处理优先，切换为最近更新')
                  .onClick(() => this.toggleSort())
              }
              .width('100%')
              .padding({ left: 16, right: 16 })

            }
            Row({ space: 4 }) {
              this.filterChip('全部')
              this.filterChip('待处理')
              this.filterChip('运行中')
              this.filterChip('已归档')
            }
            .width('100%')
            .padding({ left: 16, right: 16 })

          }
          .position({ x: 0, y: 0 }).width('100%').backgroundColor(GLASS).backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: { bottom: 0.5 }, color: HAIRLINE })
          .onAreaChange((_old: Area, area: Area) => { this.headerHeight = Number(area.height) })
          Row() {
            this.newThreadButton()
          }.margin({ right: 18, bottom: 18 })
        }.width('100%').height('100%')
      }
    }.width('100%').height('100%').backgroundColor(BG)
  }

  @Builder
  threadList() {
    Refresh({ refreshing: $$this.listRefreshing }) {
      if (this.reading && !this.inbox.all.length && !this.inbox.archived.length && !this.query.trim()) {
        Column() {
          LoadingRows()
        }.width('100%').height('100%').padding({ left: 16, right: 16 })
      } else if (this.filteredThreads().length === 0) {
        Column({ space: 8 }) {
          Text(this.filter !== '全部' || this.query.trim() ? '没有匹配的会话' : '暂无会话')
            .fontColor(TEXT_MUTED)
            .fontSize(15)
          if (this.filter !== '全部' || this.query.trim()) {
            Button('清除筛选').height(44)
              .fontColor(ACCENT)
              .backgroundColor(SURFACE)
              .accessibilityText('清除搜索和筛选，显示全部会话')
              .onClick(() => this.clearFilters())
          } else {
            Button('刷新列表').height(44)
              .fontColor(ACCENT)
              .backgroundColor(SURFACE)
              .enabled(!this.listRefreshing)
              .accessibilityText('刷新会话列表')
              .onClick(() => this.refreshInbox())
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.filteredThreads(), (t: Thread) => {
            ListItem() {
              Row({ space: 10 }) {
                Column({ space: 7 }) {
                  Row({ space: 8 }) {
                    Text(t.title || '未命名会话').layoutWeight(1)
                      .fontSize(16).lineHeight(24).fontWeight(FontWeight.Bold).fontColor(TEXT_MAIN)
                      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(formatRelativeTime(t.updatedAt, this.now)).fontFamily('monospace').fontSize(12).fontColor(TEXT_MUTED)
                  }.width('100%')
                  Row({ space: 6 }) {
                    Row().width(6).height(6).borderRadius(3).accessibilityLevel('no')
                      .backgroundColor(t.pendingRuntimeRequest ? PENDING : (isRunning(t) ? RUNNING :
                        (t.status === 'failed' || t.status === 'error' ? ERROR_DOT : TEXT_MUTED)))
                    Text([formatThreadStatus(t), this.projectName(t), subagentLabel(t)]
                      .filter((value: string) => !!value).join(' · '))
                      .fontSize(13).fontColor(SECONDARY_TEXT).layoutWeight(1)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.width('100%')
                }.layoutWeight(1)
              }
              .width('100%').padding({ left: 18, right: 18, top: 14, bottom: 14 })
              .border({ width: { bottom: 0.5 }, color: HAIRLINE })
              .backgroundColor(t.id === this.selectedId ? SURFACE_USER : BG)
            }
            .swipeAction({ end: this.rowActions(t) })
            .accessibilityGroup(true)
            .accessibilitySelected(t.id === this.selectedId)
            .accessibilityText((t.title || '未命名会话') + '，' + this.projectName(t) + ' ' + formatThreadStatus(t) + ' ' + subagentLabel(t) +
              '，' + formatRelativeTime(t.updatedAt, this.now))
            .onClick(() => {
              this.openThread(t)
            })
          }, (t: Thread) => t.id + this.projectName(t) + t.title + t.updatedAt + t.status + !!t.pendingRuntimeRequest +
            t.activeRunId + t.latestRunId + subagentLabel(t) + formatThreadStatus(t) + isSettled(t) + this.filter +
            (t.id === this.selectedId))
        }
        .width('100%')
        .height('100%')
        .contentStartOffset(this.headerHeight)
        .padding({ bottom: 88 })
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%').height('100%')
    .onRefreshing(() => {
      this.refreshInbox()
    })
  }
}
