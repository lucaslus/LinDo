// Lindo UI iOS / macOS SwiftUI — Visual Previews (Dark, Light, Lightweight + Max Font, WinterHearth ThemePack)
#if DEBUG
import SwiftUI

private struct LindoPreviewSampleBody: View {
    @State private var selectedScope = "a"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LindoBrandMark(size: 28, showWordmark: true)
            LindoStatusBanner(
                kind: .verify,
                title: "站点安全确认中，验证状态永不标红",
                actionLabel: "立即验证",
                onAction: {}
            )
            LindoTopicRow(
                title: "Lindo UI 多端原生组件库 SwiftUI 预览",
                authorName: "neo",
                category: "开发调优",
                tags: ["开源", "AI"],
                likes: 42,
                replies: 12,
                views: "1.2k",
                timeAgo: "刚刚",
                unread: true
            )
            LindoRadioGroup(
                options: [
                    LindoRadioOption(value: "a", label: "仅主帖 (#1)", description: "导出当前话题首楼内容"),
                    LindoRadioOption(value: "b", label: "全部已加载楼层"),
                ],
                selected: $selectedScope
            )
            HStack(spacing: 8) {
                LindoButton("取消", variant: .tonal, action: {})
                LindoButton("确认", variant: .primary, action: {})
            }
        }
        .padding(16)
    }
}

struct LindoUI_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LindoThemeRoot(isDark: true) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Dark Default")

            LindoThemeRoot(isDark: false, brandTheme: .geekBlue) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Light Geek Blue")

            LindoThemeRoot(isDark: true, isLightweight: true, fontScale: LindoFontScalePreset.maximum.scale) {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Lightweight 1.28x")

            LindoThemeRoot(isDark: true, themePackId: "winter_hearth") {
                LindoPreviewSampleBody()
            }
            .previewDisplayName("Winter Hearth Pack")
        }
    }
}
#endif
