import { SURFACE, CONTROL } from './Theme'

@Component
export struct LoadingRows {
  build() {
    Column({ space: 10 }) {
      ForEach([72, 56, 84], (width: number) => {
        Column({ space: 12 }) {
          Row().width(width + '%').height(16).borderRadius(8).backgroundColor(CONTROL)
          Row().width('38%').height(12).borderRadius(6).backgroundColor(CONTROL)
        }
        .width('100%').padding(16).alignItems(HorizontalAlign.Start)
        .backgroundColor(SURFACE).borderRadius(14)
      })
    }
    .width('100%').accessibilityGroup(true).accessibilityText('正在加载')
  }
}
