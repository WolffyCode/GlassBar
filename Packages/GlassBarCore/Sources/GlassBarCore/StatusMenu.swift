/// One entry of another app's menu, as Accessibility reports it.
public struct MenuEntrySnapshot: Equatable, Sendable {
    /// A row the app draws itself. Selecting it has to press the control inside it.
    public struct CustomRow: Equatable, Sendable {
        public struct Control: Equatable, Sendable {
            public let childIndex: Int
            /// Whether a switch or checkbox is on; nil for other controls.
            public let isOn: Bool?

            public init(childIndex: Int, isOn: Bool?) {
                self.childIndex = childIndex
                self.isOn = isOn
            }
        }

        public let text: String
        public let control: Control?

        public init(text: String, control: Control?) {
            self.text = text
            self.control = control
        }
    }

    public let title: String
    public let isEnabled: Bool
    public let markCharacter: String?
    public let commandCharacter: String?
    public let commandModifiers: Int?
    public let commandVirtualKey: Int?
    /// Shown by the app only while a modifier key is held.
    public let isAlternate: Bool
    public let submenu: [MenuEntrySnapshot]?
    public let customRow: CustomRow?
    /// The app did not answer for this row. It keeps its place, so later rows keep their paths, but is not shown.
    public let isUnreadable: Bool

    public static let unreadable = MenuEntrySnapshot(title: "", isEnabled: false, isUnreadable: true)

    public init(title: String, isEnabled: Bool, markCharacter: String? = nil, commandCharacter: String? = nil,
                commandModifiers: Int? = nil, commandVirtualKey: Int? = nil, isAlternate: Bool = false,
                submenu: [MenuEntrySnapshot]? = nil, customRow: CustomRow? = nil, isUnreadable: Bool = false) {
        self.title = title
        self.isEnabled = isEnabled
        self.markCharacter = markCharacter
        self.commandCharacter = commandCharacter
        self.commandModifiers = commandModifiers
        self.commandVirtualKey = commandVirtualKey
        self.isAlternate = isAlternate
        self.submenu = submenu
        self.customRow = customRow
        self.isUnreadable = isUnreadable
    }
}

/// What reading a status item's menu found.
public enum MenuReading: Equatable, Sendable {
    /// The item owns no menu, so only a click on it opens what it shows.
    case noMenu
    case menu([MenuEntrySnapshot])
    case failed(String)
}

public struct MenuModifiers: OptionSet, Equatable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = MenuModifiers(rawValue: 1)
    public static let shift = MenuModifiers(rawValue: 2)
    public static let option = MenuModifiers(rawValue: 4)
    public static let control = MenuModifiers(rawValue: 8)
}

public struct MenuKeyEquivalent: Equatable, Sendable {
    /// In the form AppKit menus take: a lowercase letter or the character that stands for a special key.
    public let key: String
    public let modifiers: MenuModifiers

    public init(key: String, modifiers: MenuModifiers) {
        self.key = key
        self.modifiers = modifiers
    }
}

public enum MenuMark: Equatable, Sendable {
    case unmarked, checked, mixed
}

/// What to press when the user chooses an entry.
public struct MenuAction: Equatable, Sendable {
    /// Child indices leading from the item's menu through submenus to the row, counting every child.
    public let rowPath: [Int]
    /// Set when a control inside the row has to be pressed instead of the row.
    public let controlIndex: Int?
    /// The row's title when it was read. A row that has changed since then is not pressed.
    public let rowTitle: String

    public init(rowPath: [Int], controlIndex: Int?, rowTitle: String) {
        self.rowPath = rowPath
        self.controlIndex = controlIndex
        self.rowTitle = rowTitle
    }
}

public struct PanelMenuItem: Equatable, Sendable {
    public let title: String
    public let isEnabled: Bool
    public let mark: MenuMark
    public let keyEquivalent: MenuKeyEquivalent?
    public let submenu: [PanelMenuEntry]?
    /// Nil for entries that only open a submenu or cannot be pressed.
    public let action: MenuAction?
}

/// One entry of the menu GlassBar shows under a panel icon.
public enum PanelMenuEntry: Equatable, Sendable {
    case separator
    case item(PanelMenuItem)

    private static let untitled = "（无标题项目）"
    /// Bits of `AXMenuItemCmdModifiers`. Command is implied unless the last one is set.
    private static let shiftBit = 1
    private static let optionBit = 2
    private static let controlBit = 4
    private static let noCommandBit = 8
    private static let mixedMarks: Set<String> = ["-", "–", "—"]
    /// Virtual key codes of keys a menu cannot name with an ordinary character.
    private static let specialKeys: [Int: String] = [
        36: "\r", 48: "\t", 49: " ", 51: "\u{8}", 53: "\u{1B}", 76: "\u{3}", 117: "\u{F728}",
        115: "\u{F729}", 119: "\u{F72B}", 116: "\u{F72C}", 121: "\u{F72D}",
        126: "\u{F700}", 125: "\u{F701}", 123: "\u{F702}", 124: "\u{F703}",
        122: "\u{F704}", 120: "\u{F705}", 99: "\u{F706}", 118: "\u{F707}", 96: "\u{F708}", 97: "\u{F709}",
        98: "\u{F70A}", 100: "\u{F70B}", 101: "\u{F70C}", 109: "\u{F70D}", 103: "\u{F70E}", 111: "\u{F70F}",
    ]

    public static func entries(from snapshots: [MenuEntrySnapshot], path: [Int] = []) -> [PanelMenuEntry] {
        var entries: [PanelMenuEntry] = []
        for (index, snapshot) in snapshots.enumerated() where !snapshot.isAlternate && !snapshot.isUnreadable {
            let isSeparator = snapshot.title.isEmpty && !snapshot.isEnabled
                && snapshot.submenu == nil && snapshot.customRow == nil
            if !isSeparator {
                entries.append(.item(item(from: snapshot, path: path + [index])))
                continue
            }
            // Apps hide rows between separators, which would otherwise leave several in a row.
            if let last = entries.last, last != .separator {
                entries.append(.separator)
            }
        }
        if entries.last == .separator {
            entries.removeLast()
        }
        return entries
    }

    private static func item(from snapshot: MenuEntrySnapshot, path: [Int]) -> PanelMenuItem {
        if let row = snapshot.customRow {
            let action = row.control.map { MenuAction(rowPath: path, controlIndex: $0.childIndex, rowTitle: snapshot.title) }
            let text = snapshot.title.isEmpty ? row.text : snapshot.title
            return PanelMenuItem(title: text.isEmpty ? untitled : text,
                                 isEnabled: snapshot.isEnabled && action != nil,
                                 mark: row.control?.isOn == true ? .checked : .unmarked,
                                 keyEquivalent: nil, submenu: nil, action: action)
        }
        let submenu = snapshot.submenu.map { entries(from: $0, path: path) }
        let action = submenu == nil ? MenuAction(rowPath: path, controlIndex: nil, rowTitle: snapshot.title) : nil
        return PanelMenuItem(title: snapshot.title.isEmpty ? untitled : snapshot.title,
                             isEnabled: snapshot.isEnabled, mark: mark(snapshot.markCharacter),
                             keyEquivalent: keyEquivalent(of: snapshot), submenu: submenu, action: action)
    }

    private static func mark(_ character: String?) -> MenuMark {
        guard let character, !character.isEmpty else { return .unmarked }
        return mixedMarks.contains(character) ? .mixed : .checked
    }

    private static func keyEquivalent(of snapshot: MenuEntrySnapshot) -> MenuKeyEquivalent? {
        guard let bits = snapshot.commandModifiers else { return nil }
        let special = snapshot.commandVirtualKey.flatMap { specialKeys[$0] }
        guard let key = special ?? snapshot.commandCharacter?.lowercased(), !key.isEmpty else { return nil }
        var modifiers: MenuModifiers = []
        if bits & noCommandBit == 0 { modifiers.insert(.command) }
        if bits & shiftBit != 0 { modifiers.insert(.shift) }
        if bits & optionBit != 0 { modifiers.insert(.option) }
        if bits & controlBit != 0 { modifiers.insert(.control) }
        return MenuKeyEquivalent(key: key, modifiers: modifiers)
    }
}

/// How a click on a panel icon is carried out.
public enum ItemClickRoute: Equatable, Sendable {
    /// Show the item's menu under the icon and press what the user chooses. A status item that owns a menu
    /// opens it on either button, so this is the app's own behaviour for both.
    case panelMenu([PanelMenuEntry])
    /// The item has a menu that is empty while closed, so only the real one can show its contents.
    case emptyMenu
    /// A left click on an item without a menu: press it where it is, hidden or not, and bring the window it
    /// opens under the icon. An Accessibility press is what the app's button does on a left click.
    case pressInPlace
    /// A right click on an item without a menu: the app's own right-click menu is opened where the item is, read,
    /// closed and shown under the panel icon; an app with no right-click menu shows nothing, as on the menu bar.
    case contextMenuByClick
    case fail(String)

    public init(_ reading: MenuReading, button: ItemMouseButton) {
        switch reading {
        case .noMenu:
            self = Self.routeWithoutMenu(for: button)
        case .menu(let snapshots):
            let entries = PanelMenuEntry.entries(from: snapshots)
            self = entries.isEmpty ? .emptyMenu : .panelMenu(entries)
        case .failed(let reason):
            self = .fail(reason)
        }
    }

    /// The one place that decides what a click on an item without a menu does.
    private static func routeWithoutMenu(for button: ItemMouseButton) -> ItemClickRoute {
        switch button {
        case .left: return .pressInPlace
        case .right: return .contextMenuByClick
        }
    }
}
