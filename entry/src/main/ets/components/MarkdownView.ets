import { common } from '@kit.AbilityKit'
import { ChatDensity } from '../Storage'
import { Attachment, attachmentSize } from '../T3'
import { MessageRow } from '../MessageWindow'
import { TABLE_PREVIEW_ROWS, TextBlock, TextRun, DelegatedCard, MessageRenderCache, messageTime,
  stripMessageWrappers, LinkTarget, canOpenLink, linkedThreadId, pathPreview } from '../MessageText'
import { BG, SURFACE, SURFACE_USER, SURFACE_WARN, ACCENT, TEXT_MAIN, TEXT_MUTED,
  DELEGATED, DELEGATED_SURFACE, ERROR_DOT, HAIRLINE, ASSISTANT, CODE_HEADER, CODE_TEXT, CODE_SURFACE, CONTROL } from './Theme'

function contentKey(value: string): string {
  let hash = 0
  for (let i = 0; i < value.length; i++) {
    hash = (hash * 31 + value.charCodeAt(i)) | 0
  }
  return value.length.toString(36) + '-' + (hash >>> 0).toString(36)
}

@Component
export struct MarkdownView {
  // Observed rows mutate in place while streaming; @ObjectLink keeps the
  // expanded card state while text and delegated status update.
  @ObjectLink message: MessageRow
  @Prop chatDensity: ChatDensity = 'comfortable'
  @Prop matched: boolean = false
  @Require copyLocal: (value: string) => void = () => {}
  @Require copyLink: (value: string) => void = () => {}
  @Require threadAction: (id: string) => (() => void) | undefined = () => undefined
  @Require copyMessage: (value: string) => void = () => {}
  @Require copyFilename: (value: string) => void = () => {}
  @Require copied: (message: string) => void = () => {}
  @State expanded: boolean = false
  @State expandedTables: number[] = []
  private cache: MessageRenderCache = new MessageRenderCache()

  private delegatedInfo(): DelegatedCard | undefined {
    return this.cache.summary(this.message.text, this.message.delegatedCompletion)
  }

  private async openWeb(link: LinkTarget): Promise<void> {
    if (!canOpenLink(link)) {
      return
    }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext
      await context.openLink(link.destination)
    } catch {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '无法打开链接，请复制后重试' })
      } catch {
        // The ability may have closed while waiting for the browser.
      }
    }
  }

  private linkActions(link?: LinkTarget): void {
    if (!link) {
      return
    }
    const ui = this.getUIContext()
    if (canOpenLink(link)) {
      ui.showAlertDialog({
        title: '在浏览器中打开？',
        message: link.destination,
        buttons: [
          { value: '取消', action: () => {} },
          { value: '复制链接', action: () => this.copyLink(link.destination) },
          { value: '打开', action: () => { this.openWeb(link) } }
        ]
      })
    } else if (link.kind === 'thread') {
      const open = this.threadAction(linkedThreadId(link.destination))
      if (open) {
        ui.showAlertDialog({
          title: '会话链接',
          message: '在当前环境中打开此会话？',
          buttons: [
            { value: '取消', action: () => {} },
            { value: '复制链接', action: () => this.copyLink(link.destination) },
            { value: '打开会话', action: open }
          ]
        })
      } else {
        ui.showAlertDialog({
          title: '会话链接',
          message: '当前环境找不到此会话，请在电脑端打开。',
          primaryButton: { value: '取消', action: () => {} },
          secondaryButton: { value: '复制链接', action: () => this.copyLink(link.destination) }
        })
      }
    } else {
      ui.showAlertDialog({
        title: link.kind === 'image' ? '图片' : '文件路径',
        message: '请在电脑端打开 · …/' + pathPreview(link.destination),
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '复制路径', action: () => this.copyLink(link.destination) }
      })
    }
  }

  @Builder
  tableCard(rows: string[][], block: number) {
    Column() {
      Scroll() {
        Column() {
          ForEach(this.expandedTables.includes(block) ? rows : rows.slice(0, TABLE_PREVIEW_ROWS + 1),
            (row: string[], rowIndex: number) => {
              Row() {
                ForEach(row, (cell: string) => {
                  Text() {
                    ForEach(this.cache.runs(cell), (run: TextRun) => {
                      Span(run.text).fontSize(14)
                        .fontWeight(rowIndex === 0 || run.bold ? FontWeight.Bold : FontWeight.Normal)
                        .fontFamily(run.code ? 'monospace' : 'sans-serif')
                        .fontColor(run.link?.kind === 'web' ? ACCENT : (run.link || run.code ? ASSISTANT : TEXT_MAIN))
                        .decoration({ type: run.link?.kind === 'web' ? TextDecorationType.Underline : TextDecorationType.None })
                        .onClick(() => this.linkActions(run.link))
                    })
                  }
                  .width(126).lineHeight(20).padding({ left: 12, right: 12, top: 10, bottom: 10 })
                  .copyOption(CopyOptions.LocalDevice)
                  .onCopy(() => this.copied('已复制'))
                }, (_cell: string, index: number) => index.toString())
              }
              .backgroundColor(rowIndex === 0 ? CONTROL : (rowIndex % 2 ? SURFACE : BG))
            }, (_row: string[], index: number) => index.toString())
        }.alignItems(HorizontalAlign.Start).padding({ bottom: 8 })
      }
      .width('100%').scrollable(ScrollDirection.Horizontal).align(Alignment.Start)
      .scrollBar(BarState.Auto)
      if (rows.length > TABLE_PREVIEW_ROWS + 1) {
        Button(this.expandedTables.includes(block) ? '收起表格' : '展开完整表格', { type: ButtonType.Normal })
          .width('100%').height(44).fontSize(14).fontColor(ACCENT).backgroundColor(CONTROL)
          .onClick(() => {
            this.expandedTables = this.expandedTables.includes(block) ?
              this.expandedTables.filter((index: number) => index !== block) : this.expandedTables.concat(block)
          })
      }
    }
    .width('100%').border({ width: 1, color: CONTROL, radius: 12 }).clip(true)
  }

  @Builder
  renderBlocks() {
    ForEach(this.cache.blocks(this.delegatedInfo()?.detail ?? this.message.text, this.expanded), (part: TextBlock, block: number) => {
      if (part.divider) {
        Divider()
          .strokeWidth(1)
          .color(CONTROL)
          .opacity(0.85)
          .width('100%')
          .margin({ top: 2, bottom: 2 })
      } else if (part.table) {
        this.tableCard(part.table, block)
      } else if (part.code) {
        Column({ space: 6 }) {
          Row({ space: 12 }) {
            Text(part.language || '代码').fontSize(12).fontColor(CODE_TEXT)
              .fontFamily('monospace')
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .constraintSize({ maxWidth: '60%' }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Blank()
            Button('复制', { type: ButtonType.Normal })
              .height(44)
              .padding({ left: 10, right: 10 })
              .fontSize(12)
              .fontColor(CODE_TEXT)
              .backgroundColor(Color.Transparent)
              .borderRadius(8)
              .accessibilityText('复制代码')
              .onClick(() => this.copyLocal(part.text))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center).backgroundColor(CODE_HEADER)
          Scroll() {
            Text(part.text)
              .fontFamily('monospace')
              .fontSize(14)
              .fontColor(CODE_TEXT)
              .lineHeight(21)
              .copyOption(CopyOptions.LocalDevice)
              .onCopy(() => this.copied('代码已复制'))
          }
          .scrollable(ScrollDirection.Horizontal)
          .align(Alignment.Start).scrollBar(BarState.Auto)
          .width('100%').padding({ left: 14, right: 14, top: 6, bottom: 14 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .backgroundColor(CODE_SURFACE)
        .clip(true)
        .borderRadius(12)
      } else {
        Text() {
          ForEach(this.cache.runs(part.text), (run: TextRun) => {
            if (run.link) {
              Span(run.text)
                .fontSize(run.heading ? 18 : 15.5)
                .fontWeight(run.bold || run.heading ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(run.link.kind === 'web' ? ACCENT : ASSISTANT)
                .decoration({ type: run.link.kind === 'web' ? TextDecorationType.Underline : TextDecorationType.None })
                .onClick(() => this.linkActions(run.link))
            } else {
              Span(run.text)
                .fontSize(run.heading ? (run.heading <= 2 ? 19 : 17) : (run.code ? 14 : 15.5))
                .fontWeight(run.heading || run.bold ? FontWeight.Bold : FontWeight.Normal)
                .fontStyle(run.italic === true ? FontStyle.Italic : FontStyle.Normal)
                .decoration({
                  type: run.strike === true ? TextDecorationType.LineThrough : TextDecorationType.None
                })
                .fontFamily(run.code ? 'monospace' : 'sans-serif')
                .fontColor(run.quoteBar || run.code ? ASSISTANT : TEXT_MAIN)
            }
          }, (run: TextRun, index: number) => index.toString() + ':' + run.heading.toString() + ':' +
            (run.bold ? 'b' : '') + (run.code ? 'c' : '') + (run.italic === true ? 'i' : '') +
            (run.strike === true ? 's' : '') + (run.quoteBar ? 'q' : '') + ':' + contentKey(run.text) +
            (run.link ? run.link.kind + contentKey(run.link.destination) : ''))
        }
        .lineHeight(24.5)
        .copyOption(CopyOptions.LocalDevice)
        .onCopy(() => this.copied('已复制'))
      }
    }, (part: TextBlock, index: number) => index.toString() + ':' + (part.divider ? 'd' : '') +
      (part.code ? 'c' : '') + ':' + part.language + ':' + contentKey(part.text))
  }

  @Builder
  delegatedCard() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row().width(6).height(6).borderRadius(3).backgroundColor(this.delegatedInfo()?.failed ? ERROR_DOT : DELEGATED)
        Text(this.delegatedInfo()?.status + ' · ' + this.delegatedInfo()?.title)
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(TEXT_MAIN).layoutWeight(1)
          .maxLines(this.expanded ? 10 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(messageTime(this.message.createdAt)).fontSize(12).fontColor(TEXT_MUTED)
        Text(this.expanded ? '⌄' : '›').fontSize(18).fontColor(DELEGATED)
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .accessibilityText(this.delegatedInfo()?.status + '，' + this.delegatedInfo()?.title + '，' + (this.expanded ? '已展开' : '已收起'))
      .accessibilityDescription(this.expanded ? '双击收起详情' : '双击展开详情')
      .onClick(() => {
        this.expanded = !this.expanded
      })
      if (this.expanded && this.delegatedInfo()?.detail) {
        this.renderBlocks()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 10, right: 10, bottom: this.expanded ? 10 : 0 })
    .backgroundColor(this.delegatedInfo()?.failed ? SURFACE_WARN : DELEGATED_SURFACE)
    .border({ width: 0.5, color: HAIRLINE, radius: 11 })
  }

  @Builder
  bubble() {
    if (this.delegatedInfo()) {
      this.delegatedCard()
    } else {
      Row() {
        Column({ space: this.chatDensity === 'compact' ? 2 : 4 }) {
          if (this.message.text) {
            this.renderBlocks()
          }
          Row({ space: 8 }) {
            Text(this.message.role === 'user' ? '你' : '助手')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.message.role === 'user' ? ACCENT : ASSISTANT)
            Text(messageTime(this.message.createdAt)).fontSize(12).fontColor(TEXT_MUTED)
            if (this.matched) {
              Text('当前匹配').fontSize(12).fontColor(ACCENT).fontWeight(FontWeight.Medium)
            }
            if (this.message.text) {
              Button('复制', { type: ButtonType.Normal })
                .height(44)
                .padding({ left: 10, right: 10 })
                .fontSize(12)
                .fontColor(TEXT_MUTED)
                .backgroundColor(Color.Transparent)
                .borderRadius(8)
                .accessibilityText('复制消息内容')
                .onClick(() => {
                  this.copyMessage(stripMessageWrappers(this.message.text).trim())
                })
            }
          }
        }
        .width(this.message.role === 'user' ? '88%' : '100%')
        .alignItems(HorizontalAlign.Start)
        .padding(this.message.role === 'user' ? { left: 14, right: 14, top: 12 } : 0)
        .backgroundColor(this.message.role === 'user' ? SURFACE_USER : Color.Transparent)
        .borderRadius({ topLeft: 18, topRight: 18, bottomLeft: 18, bottomRight: this.message.role === 'user' ? 6 : 18 })
      }
      .width('100%')
      .justifyContent(this.message.role === 'user' ? FlexAlign.End : FlexAlign.Start)
    }
  }

  build() {
    Column({ space: 6 }) {
      this.bubble()
      ForEach(this.message.attachments, (file: Attachment) => {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text(file.name).fontSize(14).fontColor(TEXT_MAIN).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text((file.mimeType || file.type) + ' · ' + attachmentSize(file)).fontSize(12).fontColor(TEXT_MUTED)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Button('复制文件名').fontSize(12).height(44).backgroundColor(SURFACE).fontColor(ACCENT)
            .accessibilityText('复制文件名 ' + file.name).onClick(() => this.copyFilename(file.name))
        }
        .width('88%').backgroundColor(CONTROL).borderRadius(12).padding(10)
        .alignSelf(this.message.role === 'user' ? ItemAlign.End : ItemAlign.Start)
      }, (file: Attachment, i: number) => JSON.stringify([i, file.id, file.name, file.mimeType, file.fullSizeBytes ?? file.sizeBytes]))
    }.width('100%')
  }
}
