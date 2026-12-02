import AppKit
import GlassBarCore

extension PanelContent {
    /// A message about the last click. It is shown apart from the icons, so that it moves none of them.
    public var notice: String? { icons.isEmpty ? nil : message }
    /// Why there is nothing to show; it takes the icons' place.
    var guidance: String? { icons.isEmpty ? message : nil }
}

extension ItemPressFailure {
    /// What the panel says about a failed click: a few words and no error codes, which belong to the log.
    public var panelSummary: String {
        switch self {
        case .identityUnconfirmed: return "认不出这个图标，没有点按"
        case .disappeared: return "图标已经不在菜单栏"
        case .insufficientSpace: return "菜单栏空间不够"
        case .invalidPosition: return "找不到图标的位置"
        case .clickFailed: return "点按没有完成"
        case .menuDidNotOpen: return "菜单没有打开"
        case .busy: return "上一个操作还没结束"
        case .popupDidNotOpen: return "应用没有打开窗口"
        case .popupNotMovable, .popupMovedBack: return "窗口没能移到面板下方"
        case .takeover(.userInput), .takeover(.pointerNeverRested): return "鼠标或键盘在用，已停止"
        case .takeover: return "菜单栏没有响应"
        case .menuUnavailable: return "没能打开它的菜单"
        case .menuActionFailed: return "这一项没有执行"
        }
    }
}

/// What an empty panel says: the first sentence as a heading, the rest as a quieter hint.
final class PanelGuidanceView: NSView {
    private static let symbolSide: CGFloat = 22
    private static let symbolSpacing: CGFloat = 8
    private static let lineSpacing: CGFloat = 2
    private static let sentenceEnd: Character = "。"

    private let symbol = NSImageView()
    private let heading = NSTextField(wrappingLabelWithString: "")
    private let hint = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        symbol.image = NSImage(systemSymbolName: "tray", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .regular))
        symbol.contentTintColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        for label in [heading, hint] {
            label.isSelectable = false
            addSubview(label)
        }
        addSubview(symbol)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Lays the text out no wider than `widthLimit` and returns the size it takes.
    func show(_ text: String, widthLimit: CGFloat) -> CGSize {
        let sentences = text.split(separator: Self.sentenceEnd, maxSplits: 1)
        heading.stringValue = sentences.first.map(String.init) ?? text
        hint.stringValue = sentences.count > 1 ? String(sentences[1]) : ""
        hint.isHidden = hint.stringValue.isEmpty
        // A sentence on its own is an explanation rather than a heading.
        heading.font = hint.isHidden ? .systemFont(ofSize: 12) : .systemFont(ofSize: 12.5, weight: .medium)

        let textLeft = Self.symbolSide + Self.symbolSpacing
        let widest = CGSize(width: widthLimit - textLeft, height: .greatestFiniteMagnitude)
        let headingSize = heading.sizeThatFits(widest)
        let hintSize = hint.isHidden ? .zero : hint.sizeThatFits(widest)
        let hintHeight = hint.isHidden ? 0 : Self.lineSpacing + hintSize.height
        let height = ceil(max(Self.symbolSide, headingSize.height + hintHeight))

        let textBottom = (height - headingSize.height - hintHeight) / 2
        hint.frame = CGRect(origin: CGPoint(x: textLeft, y: textBottom), size: hintSize)
        heading.frame = CGRect(origin: CGPoint(x: textLeft, y: textBottom + hintHeight), size: headingSize)
        symbol.frame = CGRect(x: 0, y: (height - Self.symbolSide) / 2, width: Self.symbolSide, height: Self.symbolSide)
        frame.size = CGSize(width: ceil(textLeft + max(headingSize.width, hintSize.width)), height: height)
        return frame.size
    }
}

/// One line about something that went wrong.
final class PanelNoticeView: NSView {
    static let cornerRadius: CGFloat = 10
    private static let height: CGFloat = 28
    private static let leadingInset: CGFloat = 9
    private static let trailingInset: CGFloat = 11
    private static let symbolSide: CGFloat = 15
    private static let symbolSpacing: CGFloat = 5
    private static let textWidthLimit: CGFloat = 280

    private let symbol = NSImageView()
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        symbol.image = NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        symbol.contentTintColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingTail
        addSubview(symbol)
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Lays the message out and returns the size it takes.
    func show(_ text: String) -> CGSize {
        label.stringValue = text
        label.sizeToFit()
        let textWidth = ceil(min(label.frame.width, Self.textWidthLimit))
        let textLeft = Self.leadingInset + Self.symbolSide + Self.symbolSpacing
        symbol.frame = CGRect(x: Self.leadingInset, y: (Self.height - Self.symbolSide) / 2, width: Self.symbolSide, height: Self.symbolSide)
        label.frame = CGRect(x: textLeft, y: (Self.height - label.frame.height) / 2, width: textWidth, height: label.frame.height)
        return CGSize(width: textLeft + textWidth + Self.trailingInset, height: Self.height)
    }
}
