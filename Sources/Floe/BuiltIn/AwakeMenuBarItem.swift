//
//  AwakeMenuBarItem.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The cup in the menu bar while Floe keeps the Mac awake. Its menu says until when, and gives it more time or ends it.
final class AwakeMenuBarItem: NSObject, NSMenuDelegate {
    /// What the menu can add to the time it ends at.
    static let extensions: [TimeInterval] = [30 * 60, 60 * 60]

    private let awake: KeepAwake
    private let settings: AppSettings
    private let host: MenuBarHost
    private var item: (any MenuBarStatusItem)?

    init(awake: KeepAwake, settings: AppSettings, host: MenuBarHost = MenuBarHost()) {
        self.awake = awake
        self.settings = settings
        self.host = host
        super.init()
        awake.observe { [weak self] in self?.update() }
        update()
    }

    private func update() {
        guard awake.isOn else {
            item.map(host.removeItem)
            item = nil
            return
        }
        guard item == nil else { return }
        let new = host.addItem()
        let title = AwakeEnd.action
        let image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: title)
        image?.isTemplate = true
        new.statusButton?.image = image
        new.statusButton?.toolTip = title
        let menu = NSMenu()
        menu.delegate = self
        new.menu = menu
        item = new
    }

    /// Filled as it opens, so the time left is the time left now.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let end = awake.end else { return }
        menu.addItem(withTitle: end.line(now: awake.environment.now()), action: nil, keyEquivalent: "")
        if case .at = end {
            menu.addItem(withTitle: end.left(now: awake.environment.now()), action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        if case .at = end {
            for seconds in Self.extensions {
                let title = String(localized: "Add \(TimeLength.text(seconds))", bundle: .floe, comment: "A menu item that keeps the Mac awake for longer. The placeholder is a length of time, such as 30 min.")
                add(title, #selector(extend), to: menu).representedObject = seconds
            }
        }
        add(String(localized: "Let the Display Sleep", bundle: .floe, comment: "A menu item with a checkmark: the screen may go dark while the Mac is kept awake."), #selector(flipDisplay), to: menu)
            .state = awake.displayMaySleep ? .on : .off
        menu.addItem(.separator())
        add(AwakeRow.stopTitle, #selector(stop), to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func extend(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        awake.extend(by: seconds)
    }

    @objc private func flipDisplay() {
        let maySleep = !awake.displayMaySleep
        settings.awakeLetsDisplaySleep = maySleep
        // Asked again here too: after a refusal the setting may already say so.
        awake.letsDisplaySleep = maySleep
    }

    @objc private func stop() {
        _ = awake.turnOff()
    }
}
