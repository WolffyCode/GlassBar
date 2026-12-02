import AppKit
import GlassBarCore

/// Builds native menus that mirror the menu another app exposes.
@MainActor
enum PanelMenuBuilder {
    static func menu(_ entries: [PanelMenuEntry], choose: @escaping (MenuAction) -> Void) -> NSMenu {
        let menu = NSMenu()
        // The owning app's own enabled state is mirrored, so AppKit must not recompute it.
        menu.autoenablesItems = false
        for entry in entries {
            menu.addItem(menuItem(for: entry, choose: choose))
        }
        return menu
    }

    /// For an item whose menu has no content until the app opens it itself.
    static func emptyMenu(openOriginal: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let explanation = NSMenuItem(title: "这个应用只在打开菜单时生成内容", action: nil, keyEquivalent: "")
        explanation.isEnabled = false
        menu.addItem(explanation)
        menu.addItem(ClosureMenuItem(title: "在菜单栏里打开原菜单", handler: openOriginal))
        return menu
    }

    private static func menuItem(for entry: PanelMenuEntry, choose: @escaping (MenuAction) -> Void) -> NSMenuItem {
        guard case .item(let content) = entry else { return .separator() }
        let item = ClosureMenuItem(title: content.title) {
            if let action = content.action { choose(action) }
        }
        item.isEnabled = content.isEnabled
        item.state = state(for: content.mark)
        if let keyEquivalent = content.keyEquivalent {
            item.keyEquivalent = keyEquivalent.key
            item.keyEquivalentModifierMask = modifierFlags(keyEquivalent.modifiers)
        }
        if let submenu = content.submenu {
            item.submenu = menu(submenu, choose: choose)
        }
        return item
    }

    private static func state(for mark: MenuMark) -> NSControl.StateValue {
        switch mark {
        case .unmarked: return .off
        case .checked: return .on
        case .mixed: return .mixed
        }
    }

    private static func modifierFlags(_ modifiers: MenuModifiers) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}
