//
//  IconView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import SwiftUI
import Synchronization
import ThawUI

enum Palette {
    static func color(_ value: Any?) -> Color? {
        if let dynamic = value as? [String: Any] {
            guard let light = color(dynamic["light"]), let dark = color(dynamic["dark"]) else { return nil }
            return appearing(light: light, dark: dark)
        }
        return (value as? String).flatMap(color(named:))
    }

    private static let named: [String: Color] = [
        "Red": .red, "Orange": .orange, "Yellow": .yellow, "Green": .green, "Blue": .blue, "Purple": .purple,
        "Magenta": .pink, "PrimaryText": .primary, "SecondaryText": .secondary,
    ]

    /// A hex value or one of Raycast's named colors.
    private static func color(named string: String) -> Color? {
        if string.hasPrefix("#"), let hex = UInt32(string.dropFirst().prefix(6), radix: 16) {
            return Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        return named[string.replacingOccurrences(of: "color:", with: "")]
    }

    /// Raycast's `{ light, dark }`, chosen each time the color is drawn, so it follows a change of appearance
    /// while the command is open. AppKit may ask from any thread, so the choice is made outside the main actor.
    private static nonisolated func appearing(light: Color, dark: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
    }
}

struct IconView: View {
    let value: Any?
    let assetsPath: String
    /// The side at the default text size: an icon beside text grows with it.
    var size: CGFloat = 18
    /// For an `ImageRenderer`, which draws once: the image is made in that pass instead of in the background.
    var waitsForImage = false
    /// Off inside a Grid tile, which is the frame itself.
    var isFramed = true
    /// A symbol is decoration beside a row's title. Where it is all a tile shows, VoiceOver reads it.
    var isRead = false
    @Environment(\.thawTextSize) private var textSize

    private var side: CGFloat {
        textSize.scaled(size)
    }

    private enum Resolved {
        case symbol(String), thumbnail(IconSource), remote(URL), text(String), none
    }

    /// What the system has been asked about a symbol name. The probe makes an NSImage, which a row's
    /// every redraw should not repeat, and whether a name exists never changes while the app runs.
    private static let probedSymbols = Mutex<[String: Bool]>([:])

    private static func isValidSymbol(_ name: String) -> Bool {
        if let known = probedSymbols.withLock({ $0[name] }) {
            return known
        }
        let valid = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        probedSymbols.withLock { $0[name] = valid }
        return valid
    }

    @Environment(\.colorScheme) private var colorScheme

    private func resolve(_ value: Any?) -> Resolved {
        if let dict = value as? [String: Any] {
            if let path = dict["fileIcon"] as? String {
                return .thumbnail(.workspace(path: path))
            }
            // Raycast's { source: { light, dark } } picks per appearance.
            if let source = dict["source"] as? [String: Any] {
                return resolve(colorScheme == .dark ? source["dark"] ?? source["light"] : source["light"] ?? source["dark"])
            }
            return resolve(dict["source"] ?? dict["value"])
        }
        guard let string = value as? String, !string.isEmpty else { return .none }
        if string.hasPrefix("icon:") {
            let name = String(string.dropFirst(5))
            // Raycast names are CamelCase (ArrowUpCircle); most map onto SF Symbols as arrow.up.circle.
            let dotted = name.replacing(#/([a-z0-9])([A-Z])/#) { "\($0.1).\($0.2)" }.lowercased()
            let candidates = [IconSymbols.table[name] ?? IconSymbols.number(name), dotted, name.lowercased()].compactMap(\.self)
            let symbol = candidates.first { Self.isValidSymbol($0) }
            return .symbol(symbol ?? "square.dashed")
        }
        if string.hasPrefix("http"), let url = URL(string: string) {
            return .remote(url)
        }
        if IconThumbnail.isDataURI(string) {
            return .thumbnail(.data(uri: string))
        }
        // Asset names repeat across extensions (most ship an "icon.png"), so the thumbnail is keyed by the full path.
        if let path = assetPath(string) {
            return .thumbnail(.file(path: path))
        }
        return string.count <= 2 ? .text(string) : .none
    }

    /// An absolute path, or a file in the extension's assets; prefers Raycast's `name@dark.ext` variant in dark mode.
    private func assetPath(_ name: String) -> String? {
        let path = (name as NSString).isAbsolutePath ? name : URL(fileURLWithPath: assetsPath).appendingPathComponent(name).path
        if colorScheme == .dark {
            let url = URL(fileURLWithPath: path)
            let dark = url.deletingPathExtension().path + "@dark." + url.pathExtension
            if FileManager.default.fileExists(atPath: dark) {
                return dark
            }
        }
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    /// tintColor and mask can sit at any level: { value: { source, tintColor } } is common.
    private static func attribute(_ key: String, in value: Any?) -> Any? {
        guard let dict = value as? [String: Any] else { return nil }
        return dict[key] ?? attribute(key, in: dict["value"]) ?? attribute(key, in: dict["source"])
    }

    var body: some View {
        let tint = Palette.color(Self.attribute("tintColor", in: value))
        let isCircle = Self.attribute("mask", in: value) as? String == "circle"
        // Every icon sits in the same glass squircle, Raycast-style: bare
        // symbols next to squircled asset icons read as two different things.
        let squircle = self.squircle(isCircle)
        return Group {
            switch resolve(value) {
            case let .symbol(name):
                Image(systemName: name)
                    .font(.system(size: side * 0.55))
                    .foregroundStyle(tint ?? .secondary)
                    .accessibilityHidden(!isRead)
            case let .thumbnail(source):
                IconThumbnailView(source: source, size: side, waitsForImage: waitsForImage) { image in
                    // A tint makes the image a template, as Raycast does for monochrome assets.
                    if let tint {
                        image.resizable().scaledToFit().foregroundStyle(tint)
                    } else {
                        image.resizable().scaledToFill()
                    }
                }
            case let .remote(url):
                IconThumbnailView(source: .remote(url: url), size: side, waitsForImage: waitsForImage) { $0.resizable().scaledToFill() }
            case let .text(text):
                Text(text).font(.system(size: side * 0.55))
            case .none:
                Color.clear
            }
        }
        .frame(width: side, height: side)
        .background(isFramed ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear), in: squircle)
        .clipShape(squircle)
    }

    private func squircle(_ isCircle: Bool) -> RoundedRectangle {
        isCircle
            ? RoundedRectangle(cornerRadius: side / 2, style: .continuous)
            : RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
    }
}
