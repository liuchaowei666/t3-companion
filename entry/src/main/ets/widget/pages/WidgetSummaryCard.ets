const storage = new LocalStorage()

@Entry(storage)
@Component
struct WidgetSummaryCard {
  @LocalStorageProp('connected') connected: boolean = false
  @LocalStorageProp('pendingCount') pendingCount: number = 0
  @LocalStorageProp('runningCount') runningCount: number = 0
  @LocalStorageProp('failedCount') failedCount: number = 0
  @LocalStorageProp('updatedAt') updatedAt: string = ''

  @Builder
  metric(label: string, count: number, color: Resource) {
    Row({ space: 6 }) {
      Row().width(7).height(7).borderRadius(4).backgroundColor(color)
      Text(label).fontSize(13).fontColor($r('app.color.secondary_text')).layoutWeight(1)
      Text(String(count)).fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.primary_text'))
    }.width('100%').layoutWeight(1)
  }

  build() {
    Column() {
      Text('T3 Code').fontSize(15).fontWeight(FontWeight.Bold).fontColor($r('app.color.primary_text'))
      this.metric('待处理', this.pendingCount, $r('app.color.pending'))
      this.metric('运行中', this.runningCount, $r('app.color.running'))
      if (this.failedCount > 0) {
        this.metric('失败', this.failedCount, $r('app.color.error_dot'))
      }
      Text(this.connected ? '更新于 ' + this.updatedAt : '未连接').fontSize(12).fontColor($r('app.color.secondary_text'))
    }
    .alignItems(HorizontalAlign.Start).width('100%').height('100%').padding(14)
    .backgroundColor($r('app.color.page'))
    .onClick(() => {
      postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: {} })
    })
  }
}
