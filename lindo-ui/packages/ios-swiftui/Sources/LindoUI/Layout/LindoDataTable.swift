// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoDataTable (1:1 parity with Android Compose)
import SwiftUI

/// Column alignment for `LindoDataTable`.
public enum LindoTableAlign: String, Sendable, Equatable, Hashable, CaseIterable {
    case start
    case center
    case end

    var frameAlignment: Alignment {
        switch self {
        case .start: return .leading
        case .center: return .center
        case .end: return .trailing
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .start: return .leading
        case .center: return .center
        case .end: return .trailing
        }
    }
}

/// Column header and layout definition for `LindoDataTable`.
public struct LindoTableColumn: Identifiable, Sendable, Equatable, Hashable {
    public let key: String
    public let header: String
    public let align: LindoTableAlign
    public let minWidth: CGFloat
    public var id: String { key }

    /// Creates a table column definition (`minWidth` defaults to `88pt` to prevent narrow-screen collapse).
    public init(
        key: String,
        header: String,
        align: LindoTableAlign = .start,
        minWidth: CGFloat = 88
    ) {
        self.key = key
        self.header = header
        self.align = align
        self.minWidth = max(44, minWidth)
    }
}

/// Data row model rendered by `LindoDataTable`.
public struct LindoTableRow: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let cells: [String]

    /// Creates a table row.
    public init(id: String, cells: [String]) {
        self.id = id
        self.cells = cells
    }
}

/// LD-DATA-TABLE: Horizontally scrollable hairline-grid data table with guaranteed column `minWidth`,
/// subtle header surface, optional striping/dense mode, and `tabular-nums` on `.end`-aligned numeric columns.
public struct LindoDataTable: View {
    @Environment(\.lindoTheme) private var theme

    public let columns: [LindoTableColumn]
    public let rows: [LindoTableRow]
    public let caption: String?
    public let dense: Bool
    public let striped: Bool
    public let emptyLabel: String
    public let accessibilityId: String?

    /// Creates a data table.
    public init(
        columns: [LindoTableColumn],
        rows: [LindoTableRow],
        caption: String? = nil,
        dense: Bool = false,
        striped: Bool = false,
        emptyLabel: String = "暂无数据",
        accessibilityId: String? = nil
    ) {
        self.columns = columns
        self.rows = rows
        self.caption = caption
        self.dense = dense
        self.striped = striped
        self.emptyLabel = emptyLabel
        self.accessibilityId = accessibilityId
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let vPad: CGFloat = dense ? 7 : 10
        let hPad: CGFloat = dense ? 10 : 12

        VStack(alignment: .leading, spacing: 6) {
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(theme.metaFont(12, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
            }

            if rows.isEmpty {
                LindoEmptyState(emptyLabel, iconName: "Table", compact: true)
                    .background(p.surface.cardSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                        // Header row (column widths synchronized with all data rows via SwiftUI Grid)
                        GridRow {
                            ForEach(Array(columns.enumerated()), id: \.element.id) { idx, col in
                                Text(col.header)
                                    .font(theme.metaFont(12, weight: .semibold))
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .multilineTextAlignment(col.align.textAlignment)
                                    .padding(.horizontal, hPad)
                                    .padding(.vertical, vPad)
                                    .frame(minWidth: col.minWidth, maxWidth: .infinity, maxHeight: .infinity, alignment: col.align.frameAlignment)
                                    .overlay(alignment: .leading) {
                                        if idx > 0 {
                                            LindoDivider(vertical: true, soft: true)
                                        }
                                    }
                            }
                        }
                        .background(p.surface.subtleSurface)

                        // Data rows
                        ForEach(Array(rows.enumerated()), id: \.element.id) { rowIdx, row in
                            LindoDivider(soft: true)
                                .gridCellUnsizedAxes(.horizontal)
                            GridRow {
                                ForEach(Array(columns.enumerated()), id: \.element.id) { colIdx, col in
                                    let cellText = colIdx < row.cells.count ? row.cells[colIdx] : ""
                                    let font = col.align == .end
                                        ? theme.readingFont(dense ? 13 : 13.5).monospacedDigit()
                                        : theme.readingFont(dense ? 13 : 13.5)
                                    Text(cellText)
                                        .font(font)
                                        .foregroundStyle(p.surface.inkBody)
                                        .multilineTextAlignment(col.align.textAlignment)
                                        .padding(.horizontal, hPad)
                                        .padding(.vertical, vPad)
                                        .frame(minWidth: col.minWidth, maxWidth: .infinity, maxHeight: .infinity, alignment: col.align.frameAlignment)
                                        .overlay(alignment: .leading) {
                                            if colIdx > 0 {
                                                LindoDivider(vertical: true, soft: true)
                                            }
                                        }
                                }
                            }
                            .background(striped && rowIdx % 2 == 1 ? p.surface.subtleSurface.opacity(0.45) : p.surface.cardSurface)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
