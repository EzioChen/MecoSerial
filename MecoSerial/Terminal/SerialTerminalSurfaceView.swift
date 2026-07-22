import AppKit
import GhosttyTerminal
import SwiftUI

/// Ghostty's stock AppKit host only pops a Copy menu when right-clicking an
/// existing selection. Serial consoles expect a normal context menu always.
@MainActor
final class SerialAppTerminalView: AppTerminalView {
    var onClearTerminal: (() -> Void)?
    var onTerminalFocusChange: ((Bool) -> Void)?

    override func selectionContextMenu() -> NSMenu {
        let menu = NSMenu()

        let copyItem = NSMenuItem(
            title: "Copy",
            action: #selector(copy(_:)),
            keyEquivalent: ""
        )
        copyItem.target = self
        menu.addItem(copyItem)

        let pasteItem = NSMenuItem(
            title: "Paste",
            action: #selector(pasteFromClipboard(_:)),
            keyEquivalent: ""
        )
        pasteItem.target = self
        menu.addItem(pasteItem)

        menu.addItem(.separator())

        let selectAllItem = NSMenuItem(
            title: "Select All",
            action: #selector(selectAll(_:)),
            keyEquivalent: ""
        )
        selectAllItem.target = self
        menu.addItem(selectAllItem)

        menu.addItem(.separator())

        let clearItem = NSMenuItem(
            title: "Clear Terminal",
            action: #selector(clearTerminal(_:)),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        return menu
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        NSMenu.popUpContextMenu(selectionContextMenu(), with: event, for: self)
    }

    override func rightMouseUp(with _: NSEvent) {
        // Menu is presented on mouse-down.
    }

    override func menu(for _: NSEvent) -> NSMenu? {
        selectionContextMenu()
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        onTerminalFocusChange?(true)
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        onTerminalFocusChange?(false)
        return result
    }

    @objc private func pasteFromClipboard(_: Any?) {
        _ = performBindingAction("paste_from_clipboard")
    }

    @objc private func clearTerminal(_: Any?) {
        if let onClearTerminal {
            onClearTerminal()
            return
        }
        if !performBindingAction("clear_screen") {
            sendText("\u{0c}")
        }
    }
}

extension SerialAppTerminalView: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(pasteFromClipboard(_:)):
            let text = NSPasteboard.general.string(forType: .string)
            return text?.isEmpty == false
        default:
            return true
        }
    }
}

/// Drop-in replacement for ``TerminalSurfaceView`` with a full right-click menu.
struct SerialTerminalSurfaceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var context: TerminalViewState
    private let onClearTerminal: (() -> Void)?
    private let focusBinding: FocusState<Bool>.Binding?

    init(
        context: TerminalViewState,
        onClearTerminal: (() -> Void)? = nil
    ) {
        self.context = context
        self.onClearTerminal = onClearTerminal
        focusBinding = nil
    }

    private init(
        context: TerminalViewState,
        onClearTerminal: (() -> Void)?,
        focusBinding: FocusState<Bool>.Binding?
    ) {
        self.context = context
        self.onClearTerminal = onClearTerminal
        self.focusBinding = focusBinding
    }

    var body: some View {
        Representable(
            context: context,
            onClearTerminal: onClearTerminal,
            focusBinding: focusBinding
        )
        .background(.clear)
        .onChange(of: colorScheme) { newScheme in
            context.adopt(colorScheme: newScheme)
        }
        .onAppear {
            context.adopt(colorScheme: colorScheme)
        }
    }

    func terminalFocusOnAppear(
        _ condition: FocusState<Bool>.Binding
    ) -> some View {
        SerialTerminalSurfaceView(
            context: context,
            onClearTerminal: onClearTerminal,
            focusBinding: condition
        )
        .onAppear {
            condition.wrappedValue = true
        }
    }
}

private struct Representable: NSViewRepresentable {
    let context: TerminalViewState
    let onClearTerminal: (() -> Void)?
    let focusBinding: FocusState<Bool>.Binding?

    func makeNSView(context _: Context) -> SerialAppTerminalView {
        let view = SerialAppTerminalView(frame: .zero)
        configure(view, initial: true)
        synchronizeFocus(view)
        return view
    }

    func updateNSView(_ view: SerialAppTerminalView, context _: Context) {
        configure(view, initial: false)
        synchronizeFocus(view)
    }

    static func dismantleNSView(_ view: SerialAppTerminalView, coordinator _: ()) {
        view.onTerminalFocusChange = nil
        view.onClearTerminal = nil
    }

    private func configure(_ view: SerialAppTerminalView, initial: Bool) {
        if initial {
            view.delegate = context
        }
        view.onClearTerminal = onClearTerminal
        view.onTerminalFocusChange = { [focusBinding] focused in
            focusBinding?.wrappedValue = focused
        }

        if view.controller !== context.controller {
            view.controller = context.controller
        }
        view.configuration = context.configuration
    }

    private func synchronizeFocus(_ view: SerialAppTerminalView) {
        guard let focusBinding else { return }

        DispatchQueue.main.async { [weak view] in
            guard let view, let window = view.window else { return }
            if focusBinding.wrappedValue {
                if window.firstResponder !== view {
                    window.makeFirstResponder(view)
                }
            } else if window.firstResponder === view {
                window.makeFirstResponder(nil)
            }
        }
    }
}
