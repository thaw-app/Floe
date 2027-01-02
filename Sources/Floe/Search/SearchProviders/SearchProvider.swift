//
//  SearchProvider.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a provider may know about one root search. The model builds it; providers read nothing else from the model.
struct SearchContext {
    /// The query as typed. Ranking and the calculator read it untrimmed.
    let query: String
    let trimmed: String
    /// The dictionary entries already read off the main thread for this query.
    var definitions: [WordDefinition] = []
    /// What `define` is called on this Mac.
    var definitionKeyword = WordDefinition.keyword
    /// The calculator's row, worked out off the main thread (see `CalculatorSearch`).
    var calculation: CalculatorRow?
    /// The answer to a word that changes a text, such as `base64 hello` (see `TextChangeSearch`).
    var changedText: AnswerRow?
    /// The folder a typed path is in, listed off the main thread (see `PathListing`).
    var pathListing: PathListing.Answer?
    var pathQuery: String?
    var favorites: [String] = []
    /// Results the user took out of the search, by `RootItem.id`.
    var hidden: Set<String> = []
    var emojiSkinTone = EmojiSkinTone.none
    /// How shell commands are treated. A context made by hand has them off, so a test of another provider sees none.
    var shell = ShellSettings.off
    /// The optional sources whose switch is on, by id. `keywords` leaves out the word of one that is off.
    var searchSources: Set<String> = []
    var checkpoints: [Checkpoint] = []
    /// The names of the user's lists in Reminders. Filled only while a reminder is being typed.
    var reminderLists: [String] = []
    /// The timers that are counting down, for `timers` to list.
    var timers: [RunningTimer] = []
    /// When Keep Awake turns itself off. Nil while it is off.
    var awakeEnd: AwakeEnd?
    /// The name of the Shortcut that sets a Focus. Empty until the user names one in Settings.
    var focusShortcut = ""
    var aliases: [String: String] = [:]
    var notesApp = NotesApp.appleNotes
    var frecency: (String) -> Double = { _ in 0 }
    /// Whether a typed path lists the hidden files of its folder among the others.
    var showsHiddenFiles = false
    /// The order a typed path's folder is listed in.
    var pathSort = PathSort.used
    /// The rows opened from this query before, by id, as UsageStore counts them.
    var picks: [String: Int] = [:]
    /// How much each app was used lately wherever it was opened, by its path, as RecentAppUse reads it.
    var appUses: [String: AppUse] = [:]
    var commands: [ExtensionCommand] = []
    var scripts: [ScriptCommand] = []
    var apps: [AppEntry] = []
    /// What Thaw can be asked to do; empty when Thaw is not installed.
    var thawActions: [ThawAction] = []
    /// What Punkto can be asked to do; empty when Punkto is not installed.
    var punktoActions: [PunktoAction] = []
    /// The terminal and the editor as they resolve now; empty when neither has an app.
    var preferredApps: [RoleApp] = []
    /// Where the Clipboard History command goes: Floe's own history, or the app chosen for the role.
    var clipboardDestination = ClipboardDestination.floe
    /// The built-in commands switched off, by settings key, as AppSettings keeps them.
    var disabledBuiltIns: Set<String> = []
    var settingsPanes: [SystemSettingsPane] = []
    /// The hosts of the SSH configuration; empty when there is none.
    var sshHosts: [SSHHost] = []
    /// The user's shortcuts from the Shortcuts app; empty while their switch in Privacy is off.
    var shortcuts: [AppleShortcut] = []
    var snippets: [Snippet] = []
    var quicklinks: [Quicklink] = []
    /// The fallbacks' ids in the order chosen; nil until the user chooses (see `Fallback.order`).
    var fallbacks: [String]?
    /// The names the user gave menu bar items, by item id.
    var menuBarItemNames: [String: String] = [:]
    /// Whether an AI source can answer; the Ask AI rows are left out when none can.
    var canAskAI = false

    init(query: String) {
        self.query = query
        trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension SearchContext {
    /// The text a query hands to a keyword: the keyword in any case, a space, then some text. The keyword
    /// alone is an ordinary search, and a quicklink or a script that answers to the same word keeps it.
    func text(after keyword: String) -> String? {
        guard trimmed.lowercased().hasPrefix(keyword.lowercased() + " ") else { return nil }
        let text = trimmed.dropFirst(keyword.count + 1).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !matchesQuicklinkOrScript else { return nil }
        return text
    }

    /// A symbol can go right before the query. Words and path prefixes need a space so “f” leaves “fire” alone
    /// and “/” still completes “/Us” while “/ fire” searches by name. The symbol alone starts its search with no text yet.
    func text(afterAliasOf item: RootItem) -> String? {
        guard let alias = RootSearch.alias(for: item, aliases: aliases), !isOff(item), !isReservedAlias(alias) else { return nil }
        guard alias.count == 1, let symbol = alias.first, symbol.isPunctuation || symbol.isSymbol,
              !PathCompletion.isPathShaped(alias)
        else {
            return text(after: alias)
        }

        guard let first = trimmed.first, matchesAlias(symbol, typed: first), !matchesQuicklinkOrScript else { return nil }
        return trimmed.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Smart quotes can change the apostrophe in either field. An exact alias always gets first choice.
    private func matchesAlias(_ symbol: Character, typed: Character) -> Bool {
        if symbol == typed { return true }
        let quotes = "'‘’"
        guard quotes.contains(symbol), quotes.contains(typed) else { return false }
        let exact = String(typed)
        guard aliases.values.contains(exact) else { return true }

        // Disabled and removed commands keep their aliases in Settings but have no row in the catalog.
        // Hosts, shortcuts and Toggle Focus take an alias too, and their rows come from providers of their own.
        let owners = CatalogSearchProvider().contribution(for: self).ranked + FocusSearchProvider().contribution(for: self).ranked + sshHostRows + shortcutRows
        return !owners.contains { item in
            RootSearch.alias(for: item, aliases: aliases) == exact && !hidden.contains(item.id)
        }
    }

    /// Switching fields would take the remaining keystrokes away from a quicklink or script.
    var isTypingQuicklinkOrScript: Bool {
        let prefix = trimmed.lowercased()
        guard !prefix.isEmpty else { return false }
        return quicklinks.contains { $0.keyword.lowercased().hasPrefix(prefix) } || scripts.contains { $0.title.lowercased().hasPrefix(prefix) }
    }

    /// A script with declared arguments whose alias was typed followed by a space (and optional text).
    func scriptArgumentAlias() -> (script: ScriptCommand, text: String)? {
        guard !aliases.isEmpty else { return nil }
        let leading = query.drop(while: \.isWhitespace)
        let typed = leading.lowercased()
        guard !typed.isEmpty else { return nil }
        for script in scripts where !script.arguments.isEmpty && !hidden.contains(RootItem.script(script).id) {
            if let text = text(afterAliasOf: script, leading: leading, typed: typed) {
                return (script, text)
            }
        }
        return nil
    }

    private func text(afterAliasOf script: ScriptCommand, leading: Substring, typed: String) -> String? {
        guard let alias = RootSearch.alias(for: .script(script), aliases: aliases), !isReservedAlias(alias) else { return nil }
        guard leading.count > alias.count, leading.prefix(alias.count).lowercased() == alias.lowercased() else { return nil }
        let after = leading.dropFirst(alias.count)
        guard after.first?.isWhitespace == true else { return nil }
        guard !isShadowed(script: script, typed: typed) else { return nil }
        return String(after).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isShadowed(script: ScriptCommand, typed: String) -> Bool {
        quicklinks.contains { link in
            let keyword = link.keyword.lowercased()
            return !keyword.isEmpty && (keyword.hasPrefix(typed) || Self.hasWordPrefix(typed, keyword))
        } || scripts.contains { other in
            if other.id == script.id {
                return other.argumentsText(in: query) != nil
            }
            let title = other.title.lowercased()
            return title.hasPrefix(typed) || Self.hasWordPrefix(typed, title)
        }
    }

    private static func hasWordPrefix(_ text: String, _ prefix: String) -> Bool {
        text.count > prefix.count && text.hasPrefix(prefix) && text.dropFirst(prefix.count).first?.isWhitespace == true
    }

    /// The dictionary reserves every possible shell prefix. A search alias only yields to the one in use.
    private func isReservedAlias(_ alias: String) -> Bool {
        if let prefix = CommandPrefix(rawValue: alias) {
            return shell.runs && shell.prefix == prefix
        }
        return alias.lowercased() == definitionKeyword || WordDefinition.isTaken(alias)
    }

    private var matchesQuicklinkOrScript: Bool {
        QuicklinkSearchProvider.keywordSearchResult(query: trimmed, links: quicklinks) != nil
            || scripts.contains { $0.argumentsText(in: trimmed) != nil }
    }

    /// As text(after:), and empty for the keyword alone: for a scope whose word by itself lists everything.
    func text(afterOrAlone keyword: String) -> String? {
        text(after: keyword) ?? (trimmed.lowercased() == keyword.lowercased() ? "" : nil)
    }

    /// As text(after:), and empty for the keyword and a space: for a scope that lists everything once the space is typed.
    func text(afterOrWithSpace keyword: String) -> String? {
        text(after: keyword) ?? (trimmed.lowercased() == keyword && query.last?.isWhitespace == true ? "" : nil)
    }

    /// Every row for no text, else the rows ranked against it.
    func ranked(_ rows: [RootItem], for text: String) -> [RootItem] {
        guard !text.isEmpty else { return rows }
        return Ranking.search(
            rows,
            query: text,
            favorites: favorites,
            alias: { RootSearch.alias(for: $0, aliases: aliases) },
            frecency: frecency,
            limit: rows.count
        ).map(\.item)
    }
}

/// What one provider adds to the root search for one query.
struct SearchContribution {
    /// Ranked with every other provider's: browsed without a query, scored against it with one.
    var ranked: [RootItem] = []
    /// Ranked only once there is a query; without one they show only as a favorite or a suggestion.
    var searchOnly: [RootItem] = []
    /// Above the ranked rows, in place of a ranked row with the same id.
    var pinned: [RootResult] = []
    /// Above everything else, under their own section titles.
    var sectioned: [RootResult] = []
    /// Below the ranked rows.
    var appended: [RootResult] = []
}

protocol SearchProvider {
    func contribution(for context: SearchContext) -> SearchContribution
}
