//
//  LauncherLayout.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Combine
import ThawUI

/// How much of the launcher shows before anything is typed.
enum LauncherLayout: String, Codable, CaseIterable, Identifiable {
    /// The panel is always full size, with the list under the search bar.
    case extended
    /// The root search is only its search bar until there is a query.
    case compact

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .extended: String(localized: "Extended", bundle: .floe, comment: "A launcher layout: the list is always shown.")
        case .compact: String(localized: "Compact", bundle: .floe, comment: "A launcher layout: only the search field until you type.")
        }
    }
}

/// What the panel is showing, reduced to the facts its size depends on.
struct LauncherPanelState: Equatable {
    /// The menu bar item search or the search of the front app's menus.
    var menuBarSearch = false
    /// The plain root search: no setup, command, menu bar search, clipboard history, file search or answer on screen.
    var isRootSearch = true
    var queryIsEmpty = true
    var textSize = ThawTextSize.default

    /// The panel at the default text size.
    static let fullSize = NSSize(width: 750, height: 474)
    /// The search bar is 65 tall with less space under it than above; 2 more evens them out.
    static let collapsedHeight: CGFloat = 67

    /// Larger text takes a larger panel, so a row holds as many words and the list as many rows. Smaller text keeps the size.
    var expandedSize: NSSize {
        NSSize(width: grown(Self.fullSize.width), height: grown(Self.fullSize.height))
    }

    var fieldHeight: CGFloat {
        grown(Self.collapsedHeight)
    }

    private func grown(_ length: CGFloat) -> CGFloat {
        max(length, textSize.scaled(length))
    }

    /// Between the two pieces: the step between siblings, so they read as one launcher.
    static let pieceGap = ThawSpacing.base

    /// Collapsed, the panel is the search bar alone.
    func isCollapsed(in layout: LauncherLayout) -> Bool {
        layout == .compact && isRootSearch && !menuBarSearch && queryIsEmpty
    }

    /// The one place the panel's size is decided.
    func contentSize(in layout: LauncherLayout) -> NSSize {
        isCollapsed(in: layout) ? NSSize(width: expandedSize.width, height: fieldHeight) : expandedSize
    }

    /// The same height in two pieces. The field's piece is as tall as the collapsed panel,
    /// so the field is where it was whether or not the pieces are separate.
    func pieceHeights(in layout: LauncherLayout) -> PanelPieceHeights {
        let height = contentSize(in: .extended).height
        return PanelPieceHeights(
            field: fieldHeight,
            gap: Self.pieceGap,
            results: height - fieldHeight - Self.pieceGap,
            isCollapsed: isCollapsed(in: layout)
        )
    }

    /// The window is the content plus `LauncherView.margin` on every side.
    func windowSize(in layout: LauncherLayout) -> NSSize {
        let size = contentSize(in: layout)
        return NSSize(width: size.width + LauncherView.margin * 2, height: size.height + LauncherView.margin * 2)
    }

    /// Dragged back this near to where it opens by itself, a panel counts as there.
    static let settleDistance: CGFloat = 16

    /// Where a panel goes when it is shown: as if it were at its full height, so the search bar is at the same spot
    /// whether or not the panel is collapsed. A panel grown for larger text stops at the top of a small screen.
    func origin(in visibleFrame: NSRect, panelSize: NSSize, moved: CGSize = .zero) -> NSPoint {
        let top = top(in: visibleFrame, moved: moved)
        return NSPoint(x: top.x - panelSize.width / 2, y: top.y - panelSize.height)
    }

    /// The middle of the full panel's top edge. A panel that was dragged is that far from where it opens by itself,
    /// and no further than the screen shows all of its glass: only the clear margin around it may hang off.
    func top(in visibleFrame: NSRect, moved: CGSize = .zero) -> NSPoint {
        let full = windowSize(in: .extended)
        let highest = visibleFrame.maxY + LauncherView.margin
        let usual = NSPoint(x: visibleFrame.midX, y: min(visibleFrame.minY + visibleFrame.height * 0.62 + full.height / 2, highest))
        guard moved != .zero else { return usual }
        let reach = max(0, (visibleFrame.width - full.width) / 2 + LauncherView.margin)
        let lowest = min(visibleFrame.minY + full.height - LauncherView.margin, highest)
        return NSPoint(
            x: usual.x + min(max(moved.width, -reach), reach),
            y: min(max(usual.y + moved.height, lowest), highest)
        )
    }

    /// How far up a panel moves for all of its glass to show: nothing while it does, and never past the top of
    /// the screen, where a panel too tall for it stops.
    static func lift(for frame: NSRect, in visibleFrame: NSRect) -> CGFloat {
        let hidden = visibleFrame.minY - LauncherView.margin - frame.minY
        let room = visibleFrame.maxY + LauncherView.margin - frame.maxY
        return max(0, min(hidden, room))
    }

    /// How far a panel with its top there is from where it opens by itself.
    func moved(toTop top: NSPoint, in visibleFrame: NSRect) -> CGSize {
        let usual = self.top(in: visibleFrame)
        let moved = CGSize(width: top.x - usual.x, height: top.y - usual.y)
        return hypot(moved.width, moved.height) < Self.settleDistance ? .zero : moved
    }

    /// Return, the keys that move the selection or pick a row, and Command-K act on the rows. The keys of the selected
    /// row's actions are held back where they are looked up (ActionKeys.handle).
    static func isRowKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags, keys: PanelKeyMap) -> Bool {
        let pressed = ActionKeys.pressed(keyCode, flags)
        return switch keyCode {
        case 36: true
        case 40 where flags.contains(.command): true
        default: keys.navigationDelta(for: pressed) != nil || keys.command(for: pressed) != nil
        }
    }
}

extension LauncherModel {
    var panelState: LauncherPanelState {
        LauncherPanelState(setup: setup, session: runner.session, mode: mode, question: question, queryIsEmpty: query.isEmpty, textSize: settings.textSize)
    }

    /// The panel's window size, sent again whenever the view on screen, the query or the layout changes it.
    func panelWindowSizes(settings: AppSettings) -> AnyPublisher<NSSize, Never> {
        // Published values arrive before they are stored, so the state is built from what is sent, the same way
        // panelState builds it from what is stored.
        $setup.combineLatest(runner.$session, $modes, $question)
            .combineLatest($query.map(\.isEmpty), settings.$launcherLayout, settings.$textSize)
            .map { views, queryIsEmpty, layout, textSize in
                LauncherPanelState(setup: views.0, session: views.1, mode: views.2.top, question: views.3, queryIsEmpty: queryIsEmpty, textSize: textSize)
                    .windowSize(in: layout)
            }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    /// Collapsed, there are no rows on screen, so the keys that act on the selected row do nothing.
    func handlePanelKey(_ event: NSEvent, layout: LauncherLayout) -> Bool {
        if let question {
            return answer(question, with: event)
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if let panel = actionPanel.panel {
            // Typing, the arrows, Return, Esc and ⌘K are the panel's, and a row's keys run that row. Other keys close
            // it and do what they do with it closed.
            let keys = settings.panelKeyMap
            let pressed = ActionKeys.pressed(event.keyCode, flags)
            // Settings synced from two Macs can give a row the keys recorded to move. The row wins, as in the search.
            if keys.command(for: pressed) != nil, panel.runRow(withKeys: pressed) {
                return true
            }
            let moves = keys.navigationDelta(for: pressed) != nil
            let isPanelKey = flags.subtracting(.shift).isEmpty || (event.keyCode == 40 && flags == .command) || moves
            if isPanelKey, panel.handleActionPanelKey(event, flags, keys: keys) {
                return true
            }
            if panel.runRow(withKeys: pressed) {
                return true
            }
            panel.closePanel()
        }
        if panelState.isCollapsed(in: layout), LauncherPanelState.isRowKey(event.keyCode, flags: flags, keys: settings.panelKeyMap) {
            return true
        }
        return handleKey(event)
    }
}

/// The one view the panel shows. It is picked here only, so what is drawn and what takes the keys never differ: a
/// command started by a hotkey or a link while a mode is open is drawn in front, and so it must also get Return.
/// Of the modes, the one entered last is shown (ModeStack).
enum OnScreen {
    /// A command's preferences or arguments, in front of everything.
    case setup(SetupRequest)
    /// An extension's view, with its alert or its error screen when it has one.
    case command(ExtensionSession)
    case menuBarSearch
    case menuItemSearch(MenuItemSearchModel)
    case clipboardHistory
    case fileSearch
    case screenshotSearch(ScreenshotSearchModel)
    case noteDesk(NoteDeskModel)
    case askAI(AskAIModel)
    case rootSearch
}

extension LauncherModel {
    /// What the panel shows now, in the order LauncherView draws it and handleKey routes to it.
    var onScreen: OnScreen {
        if let setup {
            return .setup(setup)
        }
        if let session = runner.session, session.command.mode == "view" {
            return .command(session)
        }
        return switch mode {
        case .menuBarSearch: .menuBarSearch
        case let .menuItemSearch(search): .menuItemSearch(search)
        case .clipboardHistory: .clipboardHistory
        case .fileSearch: .fileSearch
        case let .screenshotSearch(search): .screenshotSearch(search)
        case let .noteDesk(desk): .noteDesk(desk)
        case let .askAI(asking): .askAI(asking)
        case nil: .rootSearch
        }
    }
}

extension LauncherPanelState {
    /// Any view but the root search fills the panel, whichever of them is on top. The menu searches size the panel
    /// for their rows even with a setup form or a command's view in front.
    init(setup: SetupRequest?, session: ExtensionSession?, mode: LauncherMode?, question: PanelQuestion?, queryIsEmpty: Bool, textSize: ThawTextSize = .default) {
        let kind = mode?.kind
        self.init(
            showingSetup: setup != nil,
            showingCommand: session?.command.mode == "view",
            menuBarSearch: kind == .menuBarSearch || kind == .menuItemSearch,
            clipboardHistory: kind == .clipboardHistory,
            fileSearch: kind == .fileSearch || kind == .screenshotSearch || kind == .noteDesk,
            queryIsEmpty: queryIsEmpty,
            askingAI: kind == .askAI || question != nil
        )
        self.textSize = textSize
    }

    init(
        showingSetup: Bool,
        showingCommand: Bool,
        menuBarSearch: Bool,
        clipboardHistory: Bool,
        fileSearch: Bool,
        queryIsEmpty: Bool,
        askingAI: Bool = false
    ) {
        self.init(
            menuBarSearch: menuBarSearch,
            isRootSearch: !(showingSetup || showingCommand || menuBarSearch || clipboardHistory || fileSearch || askingAI),
            queryIsEmpty: queryIsEmpty
        )
    }
}

extension NSWindow {
    var topMiddle: NSPoint {
        NSPoint(x: frame.midX, y: frame.maxY)
    }

    /// Keeps the top edge and horizontal center where they are, so the search bar does not move.
    func resizeKeepingTop(to size: NSSize) {
        guard frame.size != size else { return }
        setFrame(
            NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height),
            display: true
        )
    }
}
