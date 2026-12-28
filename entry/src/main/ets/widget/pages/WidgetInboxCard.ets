import type { WidgetRow } from '../../WidgetSnapshot'

const storage = new LocalStorage()

@Entry(storage)
@Component
struct WidgetInboxCard {
  @LocalStorageProp('connected') connected: boolean = false
  @LocalStorageProp('pendingCount') pendingCount: number = 0
  @LocalStorageProp('runningCount') runningCount: number = 0
  @LocalStorageProp('failedCount') failedCount: number = 0
  @LocalStorageProp('updatedAt') updatedAt: string = ''
  @LocalStorageProp('items') items: WidgetRow[] = []

  build() {
    Column() {
      Row({ space: 8 }) {
        Text('T3 Code').fontSize(15).fontWeight(FontWeight.Bold).fontColor($r('app.color.primary_text')).layoutWeight(1)
        Text('待处理 ' + this.pendingCount).fontSize(12).fontColor($r('app.color.secondary_text'))
        Text('运行中 ' + this.runningCount).fontSize(12).fontColor($r('app.color.secondary_text'))
        if (this.failedCount > 0) {
          Text('失败 ' + this.failedCount).fontSize(12).fontColor($r('app.color.secondary_text'))
        }
      }.width('100%').layoutWeight(1)
      .onClick(() => {
        postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: {} })
      })
      if (this.items.length === 0) {
        Text(this.connected ? '暂无活动会话 · ' + this.updatedAt : '未连接')
          .fontSize(14).fontColor($r('app.color.secondary_text')).width('100%').layoutWeight(3)
          .onClick(() => {
            postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: {} })
          })
      } else {
        ForEach(this.items, (item: WidgetRow) => {
          Row({ space: 8 }) {
            Row().width(7).height(7).borderRadius(4).backgroundColor(item.status === 'pending' ?
              $r('app.color.pending') : item.status === 'running' ? $r('app.color.running') : $r('app.color.error_dot'))
            Text(item.status === 'pending' ? '待处理' : item.status === 'running' ? '运行中' : '失败')
              .fontSize(12).fontColor($r('app.color.secondary_text'))
            Text(item.title).layoutWeight(1).fontSize(14).fontColor($r('app.color.primary_text'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(item.updatedAt).fontSize(12).fontColor($r('app.color.secondary_text'))
          }.width('100%').layoutWeight(1)
          .onClick(() => {
            postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { threadId: item.threadId } })
          })
        })
        if (this.items.length < 3) {
          Blank().layoutWeight(3 - this.items.length)
        }
      }
    }.width('100%').height('100%').padding({ left: 14, right: 14, top: 6, bottom: 6 })
    .backgroundColor($r('app.color.page'))
  }
}
