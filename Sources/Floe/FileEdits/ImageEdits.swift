//
//  ImageEdits.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

/// The edits of a picture, each the system's own: ImageIO reads and writes, Vision finds the subject and the text.
nonisolated enum ImageEdits {
    /// The kinds of picture file Floe writes.
    enum Format: String, CaseIterable, Sendable {
        case png, jpeg, heic, tiff

        var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            case .tiff: .tiff
            }
        }

        /// The name of the format, the same in every language.
        var title: String {
            rawValue.uppercased()
        }

        var fileExtension: String {
            self == .jpeg ? "jpg" : rawValue
        }

        /// The format a picture file is in, or nil for one Floe does not write.
        init?(_ type: UTType) {
            switch type {
            case .png: self = .png
            case .jpeg: self = .jpeg
            case .heic, .heif: self = .heic
            case .tiff: self = .tiff
            default: return nil
            }
        }
    }

    /// How small a picture is made: a share of its size, or a length in pixels for its longer side.
    enum Size: Hashable, Sendable {
        case scale(Double)
        case longerSide(Int)

        static let offered: [Size] = [.scale(0.5), .scale(0.25), .longerSide(1920), .longerSide(1280), .longerSide(640)]

        func pixels(for longerSide: Int) -> Int {
            switch self {
            case let .scale(share): Int((Double(longerSide) * share).rounded())
            case let .longerSide(pixels): pixels
            }
        }
    }

    /// How much a format that loses detail keeps, from 0 to 1, when a picture is made smaller.
    static let smallerQuality: [Format: Double] = [.jpeg: 0.7, .heic: 0.6]
    /// How much a format that loses detail keeps when a picture is only converted or resized.
    static let keptQuality = 0.9
    /// The longer side, in pixels, of the copy looked at for see-through pixels.
    static let alphaSample = 1024
    /// How solid the least solid pixel of that copy is, of 255, for the picture to count as hiding all that is
    /// behind it.
    static let solid: UInt8 = 250

    private static let readable = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
    private static let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])

    /// The kind of picture a file's name says it is, when ImageIO reads that kind. Nothing is read from the disk:
    /// a menu asks this of every file it opens on.
    static func type(of file: URL) -> UTType? {
        guard let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image), readable.contains(type.identifier) else { return nil }
        return type
    }

    /// The formats a file can be converted to: every one but its own.
    static func conversions(for file: URL) -> [Format] {
        let own = type(of: file).flatMap(Format.init)
        return Format.allCases.filter { $0 != own }
    }

    // MARK: Edits

    /// A copy that weighs less and has every pixel. A format that loses detail keeps less of it; one that loses
    /// none is written as JPEG, or as HEIC when the picture is see-through in places, which JPEG cannot be.
    static func smaller(_ file: URL, into folder: URL) throws -> URL {
        let picture = try Picture(file)
        let format: Format = switch Format(picture.type) {
        case .jpeg: .jpeg
        case .heic: .heic
        default: picture.isSeeThrough ? .heic : .jpeg
        }
        return try picture.copy(as: format, quality: smallerQuality[format] ?? keptQuality, to: folder.appendingPathComponent(FileEditOutput.smallerName(for: file)))
    }

    static func converted(_ file: URL, to format: Format, into folder: URL) throws -> URL {
        let picture = try Picture(file)
        return try picture.copy(as: format, quality: keptQuality, to: folder.appendingPathComponent(picture.stem))
    }

    /// A copy with fewer pixels, in the format it was in when ImageIO writes that one, and as PNG when it does not.
    static func resized(_ file: URL, to size: Size, into folder: URL) throws -> URL {
        let picture = try Picture(file)
        let pixels = size.pixels(for: picture.longerSide)
        guard pixels >= 1, pixels < picture.longerSide else { throw FileEditError.alreadySmall }
        guard let image = picture.upright(longerSide: pixels) else { throw FileEditError.unreadable }
        let keepsType = writable.contains(picture.type.identifier)
        let output = folder.appendingPathComponent("\(picture.stem) \(pixels)px").appendingPathExtension(keepsType ? file.pathExtension : Format.png.fileExtension)
        try write(to: output, as: keepsType ? picture.type : .png) { destination in
            CGImageDestinationAddImage(destination, image, picture.uprightProperties.merging(options(quality: keptQuality)) { $1 } as CFDictionary)
        }
        return output
    }

    /// The picture's subjects on nothing, as PNG. Vision decides what a subject is.
    @concurrent
    static func withoutBackground(_ file: URL, into folder: URL) async throws -> URL {
        let picture = try Picture(file)
        guard let image = picture.upright(longerSide: picture.longerSide) else { throw FileEditError.unreadable }
        let handler = ImageRequestHandler(image)
        guard let subjects = try await handler.perform(GenerateForegroundInstanceMaskRequest()), !subjects.allInstances.isEmpty else {
            throw FileEditError.noSubject
        }
        let name = String(localized: "\(picture.stem) no background", bundle: .floe, comment: "The name of a file Floe wrote: the picture the placeholder names, with its background removed.")
        let output = folder.appendingPathComponent(name).appendingPathExtension(Format.png.fileExtension)
        do {
            let cut = try CIImage(cvPixelBuffer: subjects.generateMaskedImage(for: subjects.allInstances, imageFrom: handler))
            try CIContext().writePNGRepresentation(of: cut, to: output, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpaceCreateDeviceRGB())
        } catch {
            throw FileEditError.unwritable
        }
        return output
    }

    /// What Vision reads in a picture: its text, and what its codes say.
    @concurrent
    static func reading(of file: URL) async throws -> ScreenReading {
        let picture = try Picture(file)
        guard let image = picture.upright(longerSide: picture.longerSide) else { throw FileEditError.unreadable }
        return await ScreenTools.read(image)
    }

    // MARK: Reading and writing

    private static func options(quality: Double) -> [CFString: Any] {
        // A format with no see-through pixels gets white where the picture has them, not black.
        [kCGImageDestinationLossyCompressionQuality: quality, kCGImageDestinationBackgroundColor: CGColor.white]
    }

    private static func write(to file: URL, as type: UTType, _ add: (CGImageDestination) -> Void) throws {
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else {
            throw FileEditError.unwritable
        }
        add(destination)
        guard CGImageDestinationFinalize(destination) else { throw FileEditError.unwritable }
    }

    /// A picture file opened for an edit. Only a file with one picture in it is: an edit of the first of several
    /// would lose the rest without saying so.
    private struct Picture {
        let source: CGImageSource
        let type: UTType
        let properties: [CFString: Any]
        /// The file's name without its extension.
        let stem: String

        init(_ file: URL) throws {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            else { throw FileEditError.unreadable }
            guard CGImageSourceGetCount(source) == 1 else { throw FileEditError.manyPictures }
            self.source = source
            self.type = type
            self.properties = properties
            stem = file.deletingPathExtension().lastPathComponent
        }

        var longerSide: Int {
            max(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
        }

        /// Whether any of the picture shows what is behind it. Many pictures that could have such pixels have
        /// none, so the pixels are looked at, in a small copy: one pixel among thousands fades into its neighbours
        /// there and leaves them nearly solid, which is no reason to keep them.
        var isSeeThrough: Bool {
            guard properties[kCGImagePropertyHasAlpha] as? Bool == true, let image = upright(longerSide: min(longerSide, ImageEdits.alphaSample)) else { return false }
            let minimum = CIImage(cgImage: image).applyingFilter("CIAreaMinimumAlpha", parameters: [kCIInputExtentKey: CIVector(cgRect: CGRect(x: 0, y: 0, width: image.width, height: image.height))])
            var pixel = [UInt8](repeating: 0, count: 4)
            CIContext(options: [.workingColorSpace: NSNull()]).render(minimum, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            return pixel[3] < ImageEdits.solid
        }

        /// What the file says about the picture, for a copy whose pixels are already the right way up.
        var uprightProperties: [CFString: Any] {
            var kept = properties
            kept[kCGImagePropertyOrientation] = CGImagePropertyOrientation.up.rawValue
            if var tiff = kept[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = CGImagePropertyOrientation.up.rawValue
                kept[kCGImagePropertyTIFFDictionary] = tiff
            }
            return kept
        }

        /// The picture the right way up, its longer side that many pixels.
        func upright(longerSide: Int) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longerSide,
            ] as CFDictionary)
        }

        /// Writes every pixel again in a format, with what the file says about the picture. `stem` is the new
        /// file without its extension, which the format gives.
        func copy(as format: Format, quality: Double, to stem: URL) throws -> URL {
            let output = stem.appendingPathExtension(format.fileExtension)
            try ImageEdits.write(to: output, as: format.type) { destination in
                CGImageDestinationAddImageFromSource(destination, source, 0, ImageEdits.options(quality: quality) as CFDictionary)
            }
            return output
        }
    }
}
