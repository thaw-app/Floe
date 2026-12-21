//
//  Model+Composing.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// A field's text while an input method composes in it.
nonisolated enum ComposedText {
    /// What the field held before the letters being composed, and its text with them. An input method puts
    /// spaces between the syllables it reads, which nobody typed, so the letters are taken without them.
    static func read(_ text: String, marked: NSRange) -> (held: String, composed: String) {
        let whole = text as NSString
        guard marked.location != NSNotFound, NSMaxRange(marked) <= whole.length else { return (text, text) }
        let letters = String(whole.substring(with: marked).filter { !$0.isWhitespace })
        return (whole.replacingCharacters(in: marked, with: ""), whole.replacingCharacters(in: marked, with: letters))
    }
}

extension LauncherModel {
    /// The root search as its field holds it. While an input method composes, the field keeps what was typed
    /// before, and the search answers the letters being composed too.
    var fieldText: String {
        get { heldWhileComposing ?? query }
        set {
            heldWhileComposing = nil
            query = newValue
        }
    }

    /// The field in front changed its text. Marked is what an input method is composing in it, nil for nothing.
    func fieldChanged(to text: String, marked: NSRange?) {
        guard let marked else {
            // Composing ended: what was committed is the field's text now, and so is what a cancel left.
            if heldWhileComposing != nil {
                let isSearched = text == query
                fieldText = text
                // An alias waited for the composing to end, and the letters committed are the ones already searched.
                if isSearched {
                    refresh(retryingAlias: true)
                }
            }
            return
        }
        // Only the root search is searched by its field's letters here; a view over it has a field of its own.
        guard onScreen.isRootSearch, question == nil else { return }
        let read = ComposedText.read(text, marked: marked)
        heldWhileComposing = read.held
        if query != read.composed {
            query = read.composed
        }
    }
}
