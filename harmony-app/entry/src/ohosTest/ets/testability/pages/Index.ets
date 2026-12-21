@Entry
@Component
struct TestIndex {
  @State message: string = 'LinDo HarmonyOS Test Runner';

  build() {
    Row() {
      Column() {
        Text(this.message)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
      }
      .width('100%')
    }
    .height('100%')
  }
}
