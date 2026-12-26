//
//  ToastState.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

struct ToastState: Equatable {
    let id: Int
    let style: String
    let title: String
    let message: String?
    var primaryTitle: String?
    var secondaryTitle: String?

    /// The toast on one line, for where there is no footer to draw it in.
    var line: String {
        [title, message ?? ""].filter { !$0.isEmpty }.joined(separator: ": ")
    }

    /// False for a toast of spaces alone, which has nothing to read out.
    private var hasWords: Bool {
        ![title, message ?? ""].joined().allSatisfy(\.isWhitespace)
    }

    /// Whether VoiceOver is told of it. A toast sent again as it was is not, and its progress is said once.
    func isSaid(after shown: ToastState?) -> Bool {
        guard hasWords else { return false }
        guard let shown, shown.id == id else { return true }
        // Progress that opened with no words yet is said when its first words come.
        return style == "animated" ? shown.style != "animated" || !shown.hasWords : shown.line != line || shown.style != style
    }
}

extension ToastState {
    /// A toast as the extension's host sends it.
    init(fields: [String: Any]) {
        self.init(
            id: fields["id"] as? Int ?? 0,
            style: fields["style"] as? String ?? "success",
            title: fields["title"] as? String ?? "",
            message: fields["message"] as? String,
            primaryTitle: fields["primaryTitle"] as? String,
            secondaryTitle: fields["secondaryTitle"] as? String
        )
    }
}
