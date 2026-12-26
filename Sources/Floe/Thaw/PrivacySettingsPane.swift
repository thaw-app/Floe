//
//  PrivacySettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Thaw 3's Privacy pane: the notice, the permissions and the network list.
//  The network rows are Floe's own, since what it contacts is not what Thaw does, and Thaw's
//  capture inspector and connection status sections have nothing to describe here.
//  The search sources' switches, the switch for the index of file names, the switch that keeps
//  AI on this Mac, the row about follow-up questions and the row about iCloud are Floe's too.
//  The tabs are Thaw's ThawTabStrip in a section header, as Thaw's SettingsPaneTabs places it.

import SwiftUI
import ThawUI

/// What the app may see and where anything goes: the permissions it holds, the network calls it makes, and the log
/// it writes when asked.
struct PrivacySettingsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var fileIndex: FileIndexStatus
    private let permissions: AppPermissions
    private let usage: UsageStore
    private let receipts: ReceiptStore
    private let calculations: CalculatorHistory
    private let trustURL: URL?
    @Environment(\.openURL) private var openURL
    @State private var forgotSearches = false
    @State private var forgotReceipts = false
    @State private var tab = PrivacyTab.access

    init(settings: AppSettings, stores: SettingsStores, trustURL: URL? = AppInfo.trustURL) {
        self.settings = settings
        self.trustURL = trustURL
        fileIndex = stores.fileIndex
        permissions = stores.permissions
        usage = stores.usage
        receipts = stores.receipts
        calculations = stores.calculations
    }

    var body: some View {
        Form {
            ThawSection {
                EmptyView()
            } footer: {
                // SettingsPrivacyNotice has no place for a link, so this is its pill with one.
                SettingsWarningPill(
                    title: "No analytics",
                    message: "Floe collects no analytics or usage data. What you open, and how often, stays in a file on this Mac. The network calls it makes are listed under Network.",
                    systemImage: "hand.raised.fill",
                    tint: .green,
                    secondaryActionTitle: trustURL == nil ? nil : LocalizedStringResource("See what Floe can reach", bundle: .floe, comment: "A link to the web page that lists what the app can reach on the Mac and over the network."),
                    secondaryAction: trustURL.map { url in { openURL(url) } }
                )
            }
            SettingsTabs(selection: $tab)
            switch tab {
            case .access: accessSections
            case .network: networkSection
            case .kept: keptSections
            }
        }
        .formStyle(.grouped)
        // The grant happens in System Settings; look again whenever this page comes back.
        .onAppear { permissions.refreshPermissionsState() }
    }

    /// What Floe may read or run on this Mac: the permissions, the search sources, commands, reminders, contacts and extensions.
    @ViewBuilder private var accessSections: some View {
        ThawSection("Permissions") {
            ForEach(permissions.allPermissions) { permission in
                LabeledContent {
                    PermissionStatusControl(permission: permission)
                } label: {
                    PermissionLabel(permission: permission)
                    Text(verbatim: permission.details.joined(separator: " "))
                }
            }
        }
        ThawSection("Search Sources") {
            let fileSearchIsOn = settings.isOn(.fileSearch)
            ForEach(SearchSourceInfo.switches) { source in
                Toggle(isOn: isOn(source)) {
                    Text(source.title)
                    Text(source.detail)
                }
                .disabled(source == .files && !fileSearchIsOn)
            }
            Toggle(isOn: $settings.indexesFileNames) {
                Text("Fast file search")
                Text("Floe keeps the names of your files, in memory and in a file on this Mac, so file search answers as you type. Switching this off deletes the file. macOS will ask about Desktop, Documents, Downloads and iCloud Drive.")
            }
            .disabled(!fileSearchIsOn)
            if !fileSearchIsOn {
                Text("File Search is off in Settings › Commands, so no files are searched and the list of file names is deleted.", comment: "Under the Files and Fast file search switches in Privacy, while File Search is switched off.")
                    .font(ThawType.detail)
                    .foregroundStyle(ThawInk.supporting)
            }
            if settings.keepsFileIndex, let line = fileIndex.state?.line {
                LabeledContent("File names held") { Text(line) }
            }
            row("SSH Hosts", String(localized: "Floe reads the host names in your SSH configuration to find them in the search, and connects by handing the name to your terminal.", bundle: .floe))
        }
        ThawSection("Shell Commands") {
            row("Commands", String(localized: "A search that starts with the prefix runs as a command in your shell, with everything your account may do. Nothing asks first.", bundle: .floe))
            row("Shell history", String(localized: "While a command is typed, the end of your shell’s history file is read to suggest earlier commands. Nothing from it is copied or kept.", bundle: .floe))
            row("Processes", String(localized: "“kill” and a name, or “port” and a number, lists your running processes. The list is read when you ask and is not kept.", bundle: .floe))
            row("Finder", String(localized: "Running a command in Finder’s folder asks Finder which folder is in front, which macOS lets you allow or refuse.", bundle: .floe))
        }
        ThawSection("Extensions") {
            Toggle(isOn: Binding(
                get: { settings.recordsExtensionAccess },
                set: { settings.setRecordsExtensionAccess($0) }
            )) {
                Text("Record what extensions reach")
                Text("Floe records the hosts, folders and programs each extension reaches. Its page in Settings shows them, and off forgets them.")
            }
            row("Shell environment", String(localized: "An extension, and every program it starts, gets only the variables tools need from your shell, such as PATH and HOME, so a token your shell exports stays out. You can pass an extension everything on its page.", bundle: .floe))
            row("GitHub and GitLab sign-in", String(localized: "An extension that signs in to GitHub or GitLab can use the GitHub or GitLab CLI’s sign-in on this Mac. Floe asks once per extension.", bundle: .floe))
        }
        ThawSection("Reminders and Events") {
            row("Reminders", String(localized: "“remind” and a sentence adds a reminder. Floe reads the names of your lists and none of your reminders.", bundle: .floe))
            row("Calendar events", String(localized: "“event” and a sentence adds an event to your default calendar. macOS asks first, and the event’s receipt deletes it again.", bundle: .floe))
        }
        ThawSection("Contacts") {
            row("People", String(localized: "“contact” and a name finds people in your Contacts. macOS asks first, and only once you type that word and a name. Nothing is saved.", bundle: .floe))
        }
    }

    /// What Floe keeps on this Mac about what it did: searches, receipts and the log.
    @ViewBuilder private var keptSections: some View {
        ThawSection("Search History") {
            Toggle(isOn: Binding(
                get: { settings.remembersSearches },
                set: { remembers in
                    settings.remembersSearches = remembers
                    if !remembers {
                        usage.forgetQueries()
                        calculations.forget()
                    }
                }
            )) {
                Text("Remember searches")
                Text("The Up arrow in an empty search brings back the last 50 searches that opened something. Off forgets them.")
            }
            LabeledContent("Remembered searches") {
                Button("Forget Them") {
                    usage.forgetQueries()
                    calculations.forget()
                    forgotSearches = true
                }
                .buttonStyle(.settingsGlass)
                .disabled(!settings.remembersSearches || forgotSearches)
            }
        }
        ThawSection("Receipts") {
            Toggle(isOn: Binding(
                get: { settings.keepsReceipts },
                set: { keeps in
                    settings.keepsReceipts = keeps
                    if !keeps {
                        receipts.forget()
                    }
                }
            )) {
                Text("Keep receipts")
                Text("The last 200 things Floe changed: commands run, files trashed, processes quit. Type “receipts” to see them. Off forgets them.")
            }
            LabeledContent("Receipts kept") {
                Button("Forget Them") {
                    receipts.forget()
                    forgotReceipts = true
                }
                .buttonStyle(.settingsGlass)
                .disabled(!settings.keepsReceipts || forgotReceipts)
            }
        }
        // Last: what Floe writes about itself, for troubleshooting, once asked to.
        DiagnosticsSettingsSection(settings: settings)
    }

    /// Every request Floe makes, and the switches that stop some of them.
    private var networkSection: some View {
        ThawSection("Network Access") {
            if let host = PrivacyNetwork.updateHost {
                row("Updates", String(localized: "Checking asks \(host) whether a newer version exists. Floe asked before it started. The switch is in General.", bundle: .floe, comment: "The placeholder is the address of a server."))
            }
            row("Extension Store", PrivacyNetwork.extensionStoreLine)
            row("Extension sign-in", String(localized: "An extension that signs in through the browser uses Raycast’s sign-in service for now: the browser returns through raycast.com, and some extensions get their token from Raycast’s servers. This is temporary: Floe’s own sign-in service is planned to replace it.", bundle: .floe, comment: "Raycast is another app's name."))
            row("AI", PrivacyNetwork.aiLine(source: settings.aiSource, baseURL: settings.aiBaseURL, tool: AskAI.configuredTool(settings), onThisMacOnly: settings.aiOnThisMacOnly))
            row("Follow-up questions", String(localized: "A follow-up in Ask AI sends that conversation’s earlier questions and answers again. Floe saves none of it.", bundle: .floe, comment: "Ask AI is the name of the feature that answers a question in the launcher."))
            Toggle(isOn: $settings.fetchesExchangeRates) {
                Text("Download exchange rates")
                Text(PrivacyNetwork.exchangeRatesLine(held: ExchangeRateStore.load()?.date))
            }
            Toggle(isOn: $settings.aiOnThisMacOnly) {
                Text("Only use AI that runs on this Mac")
                Text("A source that sends questions elsewhere is refused, for Ask AI and for extensions. Nothing else is asked in its place.")
            }
            row("iCloud", SettingsSyncText.privacyLine(isOn: settings.syncsWithICloud, includesExtensions: settings.syncsExtensionSettings, passwords: Keychain.vault.isOn))
            row("Maps", String(localized: "A search that starts with “maps” sends the text after it to Apple Maps, to find the place. Floe asks for no location, and nothing is sent for any other search.", bundle: .floe, comment: "The word in quotation marks is typed as it is and stays in English."))
            row("Release notes", String(localized: "Opening What’s New from About reads Floe’s changelog from GitHub and keeps the last copy.", bundle: .floe))
            row("Extensions", String(localized: "Each extension makes its own requests, and the images it shows are loaded from wherever it points.", bundle: .floe))
        }
    }

    /// A source's switch: on while its id is among the settings' search sources.
    private func isOn(_ source: SearchSourceInfo) -> Binding<Bool> {
        Binding {
            settings.searchSources.contains(source.id)
        } set: { isOn in
            if isOn {
                settings.searchSources.insert(source.id)
            } else {
                settings.searchSources.remove(source.id)
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: ThawSpacing.hairline) {
            Text(title)
            Text(detail).font(ThawType.detail).foregroundStyle(ThawInk.supporting)
        }
    }
}

/// The Privacy page's tabs: what Floe may reach on this Mac, what goes over the network, and what it keeps.
nonisolated enum PrivacyTab: SettingsTab {
    case access
    case network
    case kept

    var title: LocalizedStringResource {
        switch self {
        case .access: "Access"
        case .network: "Network"
        case .kept: "Kept on This Mac"
        }
    }

    var systemImage: String {
        switch self {
        case .access: "hand.raised"
        case .network: "network"
        case .kept: "internaldrive"
        }
    }
}

extension PrivacyNetwork {
    /// What the switch for exchange rates says: what is asked of whom and how often, and the day of the rates held.
    static func exchangeRatesLine(held date: String?) -> String {
        let what = String(localized: "The calculator converts money with the European Central Bank’s daily rates, downloaded about twice a day. Off removes them.", bundle: .floe)
        guard let date else { return what }
        return what + " " + String(localized: "Floe holds the rates of \(date).", bundle: .floe, comment: "The placeholder is a date as the bank writes it, such as 2026-10-07.")
    }
}

/// What the Privacy pane says about the network, kept out of the view so it can be checked.
enum PrivacyNetwork {
    /// What the store asks of GitHub and npm. Screenshots are asked for only when an extension's details are opened.
    static var extensionStoreLine: String {
        String(localized: "The Extension Store lists and downloads extensions from GitHub, with the screenshots of the one you open, and their packages from the npm registry.", bundle: .floe)
    }

    /// Where update checks go; nil in a build that has no updates, which then says nothing about them.
    static var updateHost: String? {
        let configuration = UpdateConfiguration(info: Bundle.main.infoDictionary)
        guard configuration.hasUsableFeed else { return nil }
        return URL(string: configuration.feedURL)?.host
    }

    /// Where a question goes, for the source chosen on the AI page; `tool` is the command line tool that would answer, if any.
    /// With `onThisMacOnly`, a source that is not on this Mac is said to be refused.
    static func aiLine(source: AISource, baseURL: String, tool: String? = nil, onThisMacOnly: Bool = false) -> String {
        switch source {
        case .tools where onThisMacOnly:
            guard let tool else {
                return String(localized: "A command line tool is chosen, which sends questions to its service. While the switch below is on, Floe does not ask it.", bundle: .floe)
            }
            return String(localized: "The \(tool) tool is chosen, which sends questions to its service. While the switch below is on, Floe does not ask it.", bundle: .floe, comment: "The placeholder is the name of a command line tool.")
        case .tools:
            guard let tool else { return String(localized: "The command line tool set on the AI page is not installed, so no question is sent.", bundle: .floe) }
            return String(localized: "Questions go to the \(tool) tool, which sends them to the service it is signed in to, on your account there.", bundle: .floe, comment: "The placeholder is the name of a command line tool.")
        case .appleIntelligence:
            return String(localized: "Questions are answered by Apple Intelligence on this Mac. Nothing is sent anywhere.", bundle: .floe)
        case .api:
            let url = AIEndpoint.chatURL(baseURL: baseURL)
            guard let host = url?.host else { return String(localized: "Questions go to the address set on the AI page, once it is filled in.", bundle: .floe) }
            let isOnThisMac = AIEndpoint.isOnThisMac(url)
            if onThisMacOnly, !isOnThisMac {
                return String(localized: "\(host) is chosen, which is not on this Mac. While the switch below is on, Floe refuses to ask it, so no question is sent.", bundle: .floe, comment: "The placeholder is the address of a server.")
            }
            return isOnThisMac
                ? String(localized: "Questions go to the server on this Mac at \(host). Nothing leaves the machine.", bundle: .floe, comment: "The placeholder is the address of a server.")
                : String(localized: "Questions go to \(host), with your key, and nowhere else.", bundle: .floe, comment: "The placeholder is the address of a server.")
        }
    }
}
