//
//  MarkdownImages.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ImageIO

/// Images written into the text itself as a data: address, the way Raycast extensions draw their charts and gauges.
nonisolated enum InlineImage {
    /// The image's bytes, or nil for an address that is not data: or that does not decode.
    static func data(from url: URL) -> Data? {
        IconThumbnail.data(fromURI: withoutRaycastOptions(url.absoluteString))
    }

    /// Raycast reads `?raycast-width=200`, `raycast-height` and `raycast-tint-color` off the end of an image's
    /// address, a data: address too. They are not part of the image, so they are cut off before it is decoded.
    /// A question mark that belongs to the image stays.
    static func withoutRaycastOptions(_ uri: String) -> String {
        raycastOptions(uri).map { String($0.rest) } ?? uri
    }

    /// The address before Raycast's options, and the options as `name=value`, when every option at the end is Raycast's.
    static func raycastOptions(_ uri: String) -> (rest: Substring, options: [Substring])? {
        guard let mark = uri.lastIndex(of: "?") else { return nil }
        let options = uri[uri.index(after: mark)...].split(separator: "&")
        guard !options.isEmpty, options.allSatisfy({ $0.hasPrefix("raycast-") }) else { return nil }
        return (uri[..<mark], options)
    }

    /// Decodes off the main actor.
    @concurrent
    static func image(at url: URL, maxWidth: Int, maxHeight: Int) async -> CGImage? {
        guard let data = data(from: url), !Task.isCancelled else { return nil }
        return RemoteImage.image(from: data, maxWidth: maxWidth, maxHeight: maxHeight)
    }
}

nonisolated extension IconThumbnail {
    static func isDataURI(_ uri: String) -> Bool {
        uri.prefix("data:".count).lowercased() == "data:"
    }

    static func data(fromURI uri: String) -> Data? {
        guard isDataURI(uri), let comma = uri.firstIndex(of: ",") else { return nil }
        let payload = uri[uri.index(after: comma)...]
        let decoded = percentDecoded(payload)
        if uri[..<comma].contains(";base64") {
            return decoded.flatMap { Data(base64Encoded: $0) }
        }
        return decoded ?? Data(payload.utf8)
    }

    /// Percent escapes encode bytes, including values that cannot appear in UTF-8 text.
    private static func percentDecoded(_ payload: Substring) -> Data? {
        guard payload.utf8.contains(0x25) else { return Data(payload.utf8) }
        var bytes = payload.utf8.makeIterator()
        var decoded = Data()
        while let byte = bytes.next() {
            if byte == 0x25 {
                guard let high = bytes.next().flatMap(hexDigit), let low = bytes.next().flatMap(hexDigit) else { return nil }
                decoded.append(high * 16 + low)
            } else {
                decoded.append(byte)
            }
        }
        return decoded
    }

    private static func hexDigit(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30 ... 0x39: byte - 0x30
        case 0x41 ... 0x46: byte - 0x41 + 10
        case 0x61 ... 0x66: byte - 0x61 + 10
        default: nil
        }
    }
}

nonisolated extension RemoteImage {
    /// Keep the server's query spelling and order, since its signature may depend on both.
    static func markdownURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let items = components.percentEncodedQueryItems
        else { return url }
        let serverItems = items.filter { !RaycastImageSize.isDisplayOption($0.name.removingPercentEncoding ?? $0.name) }
        guard serverItems.count != items.count else { return url }
        components.percentEncodedQueryItems = serverItems.isEmpty ? nil : serverItems
        return components.url ?? url
    }

    /// An image fitted to `maxWidth` by `maxHeight` pixels, from the web or from the text itself. A bitmap is
    /// downsampled to fit without cropping or scaling up. A vector such as SVG is drawn to fit the box.
    static func image(from data: Data, maxWidth: Int, maxHeight: Int) -> CGImage? {
        guard maxWidth > 0, maxHeight > 0 else { return nil }
        let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        if let source, let size = pixelSize(of: source) {
            // ImageIO can decode more than the thumbnail requires. Do not hand oversized sources to NSImage either.
            guard IconThumbnail.fitsSourcePixelLimit(width: size.width, height: size.height) else { return nil }
            let factor = min(1, CGFloat(maxWidth) / CGFloat(size.width), CGFloat(maxHeight) / CGFloat(size.height))
            let longer = max(1, Int((CGFloat(max(size.width, size.height)) * factor).rounded()))
            return source.thumbnail(at: CGImageSourceGetPrimaryImageIndex(source), maxPixelSize: longer)
        }
        // As in `IconThumbnail.drawn`: a size that is zero or not finite would make a bitmap of no size or a crash.
        guard let vector = NSImage(data: data), vector.size.width > 0, vector.size.height > 0,
              vector.size.width.isFinite, vector.size.height.isFinite
        else { return nil }
        let factor = min(CGFloat(maxWidth) / vector.size.width, CGFloat(maxHeight) / vector.size.height)
        let width = max(1, Int((vector.size.width * factor).rounded()))
        let height = max(1, Int((vector.size.height * factor).rounded()))
        return IconThumbnail.draw(vector, width: width, height: height, scale: factor)
    }

    /// The bitmap's size as it is shown: a photo the camera stored on its side is turned upright first.
    private static func pixelSize(of source: CGImageSource) -> (width: Int, height: Int)? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        // Orientations 5 to 8 are turned a quarter, so width and height trade places.
        let turned = (5 ... 8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
        return turned ? (height, width) : (width, height)
    }
}

/// The size, in points, an extension asks an image in its text to be drawn at, with `?raycast-width=200` and
/// `raycast-height` in its address. Either may be missing.
nonisolated struct RaycastImageSize: Equatable {
    var width: CGFloat?
    var height: CGFloat?

    init(width: CGFloat?, height: CGFloat?) {
        self.width = width
        self.height = height
    }

    init(_ url: URL) {
        var values: [String: CGFloat] = [:]
        for option in Self.options(in: url) {
            if let text = option.value, let value = Double(text), value.isFinite, value > 0 {
                values[option.name] = CGFloat(value)
            }
        }
        self.init(width: values["raycast-width"], height: values["raycast-height"])
    }

    static func isDisplayOption(_ name: String) -> Bool {
        name == "raycast-width" || name == "raycast-height" || name == "raycast-tint-color"
    }

    private static func options(in url: URL) -> [URLQueryItem] {
        guard url.scheme?.lowercased() == "data" else {
            return URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems ?? []
        }
        return (InlineImage.raycastOptions(url.absoluteString)?.options ?? []).compactMap { option in
            let pair = option.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { return nil }
            return URLQueryItem(name: String(pair[0]), value: String(pair[1]))
        }
    }

    /// Whether the extension asked for no size, so the image is fitted to the room it has.
    var isEmpty: Bool {
        width == nil && height == nil
    }
}
