//
//  ImageEditsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreGraphics
@testable import Floe
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// A folder of pictures drawn for a test, removed when the test lets go of it.
final class PictureFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("floe-edits-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// A picture with detail in every pixel, so how much a format keeps changes what it weighs. Its pixels can be
    /// see-through whichever is asked for, as most pictures' can; with `seeThrough` half of them are.
    /// `solid` is how solid the other pixels are, of 255.
    static func drawing(width: Int, height: Int, seeThrough: Bool = false, solid: UInt8 = 255) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        var generator = SystemRandomNumberGenerator()
        for row in 0 ..< height {
            for column in 0 ..< width {
                let pixel = row * context.bytesPerRow + column * 4
                for part in 0 ..< 3 {
                    pixels[pixel + part] = .random(in: 0 ... solid, using: &generator)
                }
                pixels[pixel + 3] = solid
            }
        }
        if seeThrough {
            context.clear(CGRect(x: 0, y: 0, width: width / 2, height: height))
        }
        return try #require(context.makeImage())
    }

    /// Writes pictures as one file, each frame the same size.
    @discardableResult
    func write(_ name: String, as type: UTType, frames: Int = 1, width: Int = 400, height: Int = 200, seeThrough: Bool = false, solid: UInt8 = 255, properties: [CFString: Any] = [:]) throws -> URL {
        let file = url.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, frames, nil))
        for _ in 0 ..< frames {
            try CGImageDestinationAddImage(destination, Self.drawing(width: width, height: height, seeThrough: seeThrough, solid: solid), properties as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return file
    }

    var names: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    static func size(of file: URL) -> (width: Int, height: Int, type: String)? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let type = CGImageSourceGetType(source) as String?
        else { return nil }
        return (width, height, type)
    }

    /// How solid the pixel in the middle of a picture file is, of 255.
    static func solidity(of file: URL) throws -> UInt8 {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: context.bytesPerRow * image.height)
        return pixels[image.height / 2 * context.bytesPerRow + image.width / 2 * 4 + 3]
    }
}

struct ImageEditsTests {
    @Test func aPictureIsKnownByItsNameAndOnlyAKindThatIsRead() {
        #expect(ImageEdits.type(of: URL(fileURLWithPath: "/tmp/a.PNG")) == .png)
        #expect(ImageEdits.type(of: URL(fileURLWithPath: "/tmp/a.jpg")) == .jpeg)
        #expect(ImageEdits.type(of: URL(fileURLWithPath: "/tmp/a.txt")) == nil)
        #expect(ImageEdits.type(of: URL(fileURLWithPath: "/tmp/a.pdf")) == nil, "a PDF is not a picture, though ImageIO draws one")
        #expect(ImageEdits.type(of: URL(fileURLWithPath: "/tmp/a")) == nil)
    }

    @Test func aPictureConvertsToEveryFormatButItsOwn() {
        #expect(ImageEdits.conversions(for: URL(fileURLWithPath: "/tmp/a.png")) == [.jpeg, .heic, .tiff])
        #expect(ImageEdits.conversions(for: URL(fileURLWithPath: "/tmp/a.jpeg")) == [.png, .heic, .tiff])
        #expect(ImageEdits.conversions(for: URL(fileURLWithPath: "/tmp/a.heif")) == [.png, .jpeg, .tiff])
        #expect(ImageEdits.conversions(for: URL(fileURLWithPath: "/tmp/a.gif")) == ImageEdits.Format.allCases)
        #expect(ImageEdits.Format.allCases.map(\.title) == ["PNG", "JPEG", "HEIC", "TIFF"])
        #expect(ImageEdits.Format.allCases.map(\.fileExtension) == ["png", "jpg", "heic", "tiff"])
    }

    @Test func madeSmallerAJPEGKeepsItsPixelsAndTheOriginalIsLeftAsItWas() async throws {
        let folder = try PictureFolder()
        let photo = try folder.write("Photo.jpg", as: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: 1.0])
        let original = try Data(contentsOf: photo)

        let result = try await FileEdit.smaller.run(on: photo)

        #expect(result.output.lastPathComponent == "Photo smaller.jpg")
        #expect(result.before == original.count)
        #expect(result.after < result.before)
        #expect(try Data(contentsOf: result.output).count == result.after)
        #expect(try Data(contentsOf: photo) == original)
        let made = try #require(PictureFolder.size(of: result.output))
        #expect(made.width == 400 && made.height == 200 && made.type == UTType.jpeg.identifier)
        #expect(folder.names == ["Photo smaller.jpg", "Photo.jpg"], "nothing else is left beside it")
    }

    @Test(arguments: [false, true])
    func madeSmallerAPictureThatLosesNothingIsWrittenInOneThatDoes(seeThrough: Bool) async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png, seeThrough: seeThrough)

        let result = try await FileEdit.smaller.run(on: shot)

        // JPEG has no see-through pixels, so a picture with them keeps them in HEIC.
        #expect(result.output.lastPathComponent == (seeThrough ? "Shot smaller.heic" : "Shot smaller.jpg"))
        #expect(PictureFolder.size(of: result.output)?.type == (seeThrough ? UTType.heic : .jpeg).identifier)
        #expect(result.after < result.before)
    }

    @Test func aPictureNearlySolidAllOverKeepsWhatItShowsThrough() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png, solid: 254)

        let result = try await FileEdit.smaller.run(on: shot)

        // JPEG would make it solid, and how little shows through is not for Floe to round away.
        #expect(result.output.lastPathComponent == "Shot smaller.heic")
        #expect(try PictureFolder.solidity(of: result.output) < UInt8.max)
    }

    @Test func aLinkToAPictureIsMeasuredAsThePicture() async throws {
        let folder = try PictureFolder()
        let photo = try folder.write("Photo.png", as: .png)
        let link = folder.url.appendingPathComponent("Link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: photo)

        let result = try await FileEdit.smaller.run(on: link)

        // The link itself is a few bytes, which nothing is smaller than.
        #expect(try result.before == Data(contentsOf: photo).count)
        #expect(result.after < result.before)
        #expect(result.output.lastPathComponent == "Link smaller.jpg")
    }

    @Test func aPictureThatComesOutNoSmallerIsNotWritten() async throws {
        let folder = try PictureFolder()
        let photo = try folder.write("Tiny.jpg", as: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: 0.05])

        await #expect(throws: FileEditError.notSmaller) { try await FileEdit.smaller.run(on: photo) }
        #expect(folder.names == ["Tiny.jpg"])
    }

    @Test func aConvertedPictureTakesNoNameThatIsTaken() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)
        let taken = folder.url.appendingPathComponent("Shot.jpg")
        try Data("mine".utf8).write(to: taken)

        let first = try await FileEdit.convert(.jpeg).run(on: shot)
        let second = try await FileEdit.convert(.jpeg).run(on: shot)

        #expect(first.output.lastPathComponent == "Shot 2.jpg")
        #expect(second.output.lastPathComponent == "Shot 3.jpg")
        #expect(try Data(contentsOf: taken) == Data("mine".utf8))
        #expect(PictureFolder.size(of: first.output)?.type == UTType.jpeg.identifier)
        #expect(folder.names == ["Shot 2.jpg", "Shot 3.jpg", "Shot.jpg", "Shot.png"])
    }

    @Test(arguments: [ImageEdits.Format.png, .heic, .tiff])
    func aPictureConvertsToEachFormat(format: ImageEdits.Format) async throws {
        let folder = try PictureFolder()
        let photo = try folder.write("Photo.jpg", as: .jpeg)

        let result = try await FileEdit.convert(format).run(on: photo)

        #expect(result.output.lastPathComponent == "Photo.\(format.fileExtension)")
        let made = try #require(PictureFolder.size(of: result.output))
        #expect(made.width == 400 && made.height == 200 && made.type == format.type.identifier)
    }

    @Test func aResizedPictureIsNamedForItsLongerSide() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)

        let half = try await FileEdit.resize(.scale(0.5)).run(on: shot)
        let fixed = try await FileEdit.resize(.longerSide(100)).run(on: shot)

        #expect(half.output.lastPathComponent == "Shot 200px.png")
        #expect(fixed.output.lastPathComponent == "Shot 100px.png")
        let made = try #require(PictureFolder.size(of: half.output))
        #expect(made.width == 200 && made.height == 100 && made.type == UTType.png.identifier)
        #expect(PictureFolder.size(of: fixed.output)?.height == 50)
    }

    @Test func aPictureIsNotResizedToASizeItIsAlreadyUnder() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)

        await #expect(throws: FileEditError.alreadySmall) { try await FileEdit.resize(.longerSide(1920)).run(on: shot) }
        await #expect(throws: FileEditError.alreadySmall) { try await FileEdit.resize(.longerSide(400)).run(on: shot) }
        #expect(folder.names == ["Shot.png"])
        #expect(ImageEdits.Size.scale(0.25).pixels(for: 4032) == 1008)
        #expect(ImageEdits.Size.longerSide(1280).pixels(for: 4032) == 1280)
    }

    @Test func aPhotoHeldSidewaysIsResizedTheRightWayUp() async throws {
        let folder = try PictureFolder()
        // Orientation 6 is a picture stored on its side: 400 by 200 pixels that show as 200 by 400.
        let photo = try folder.write("Photo.jpg", as: .jpeg, properties: [kCGImagePropertyOrientation: 6])

        let result = try await FileEdit.resize(.scale(0.5)).run(on: photo)

        let source = try #require(CGImageSourceCreateWithURL(result.output as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 100)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 200)
        #expect((properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1, "the copy is not turned a second time")
    }

    @Test func aFileOfSeveralPicturesIsNotEdited() async throws {
        let folder = try PictureFolder()
        let animation = try folder.write("Loop.gif", as: .gif, frames: 3)

        for edit in [FileEdit.smaller, .convert(.png), .resize(.scale(0.5)), .removeBackground] {
            await #expect(throws: FileEditError.manyPictures) { try await edit.run(on: animation) }
        }
        await #expect(throws: FileEditError.manyPictures) { try await ImageEdits.reading(of: animation) }
        #expect(folder.names == ["Loop.gif"])
    }

    @Test func aFileThatIsNoPictureOrIsGoneIsNotRead() async throws {
        let folder = try PictureFolder()
        let fake = folder.url.appendingPathComponent("Fake.png")
        try Data("not a picture".utf8).write(to: fake)

        await #expect(throws: FileEditError.unreadable) { try await FileEdit.smaller.run(on: fake) }
        await #expect(throws: FileEditError.unreadable) { try await FileEdit.convert(.jpeg).run(on: folder.url.appendingPathComponent("Gone.png")) }
        #expect(folder.names == ["Fake.png"])
    }

    @Test func aFolderThatTakesNoNewFileLeavesNothingBehind() async throws {
        let folder = try PictureFolder()
        let shot = try folder.write("Shot.png", as: .png)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.url.path) }

        await #expect(throws: FileEditError.unwritable) { try await FileEdit.convert(.jpeg).run(on: shot) }
        #expect(folder.names == ["Shot.png"])
    }

    @Test func aWrittenFileIsPlacedUnderTheFirstFreeName() throws {
        let folder = try PictureFolder()
        let work = try PictureFolder()
        for name in ["Plan.final.txt", "Plan.final 2.txt"] {
            try Data("taken".utf8).write(to: folder.url.appendingPathComponent(name))
        }
        let written = work.url.appendingPathComponent("Plan.final.txt")
        try Data("new".utf8).write(to: written)

        let placed = try FileEditOutput.place(written, in: folder.url)

        #expect(placed.lastPathComponent == "Plan.final 3.txt")
        #expect(try Data(contentsOf: placed) == Data("new".utf8))
        #expect(work.names.isEmpty, "the file was moved, not copied")
        #expect(throws: FileEditError.unwritable) { try FileEditOutput.place(work.url.appendingPathComponent("Missing.txt"), in: folder.url) }
    }

    @Test func theSizesReadAsBeforeAndAfter() {
        let result = FileEditResult(output: URL(fileURLWithPath: "/tmp/a.jpg"), before: 4_200_000, after: 1_100_000)
        #expect(result.sizes == "4.2 MB → 1.1 MB")
    }

    @Test func eachFailureSaysWhatItIsAboutTheFile() {
        #expect(FileEditError.unreadable.message(for: "a.png") == "Floe couldn't read a.png")
        #expect(FileEditError.manyPictures.message(for: "a.gif") == "a.gif holds more than one picture, and Floe edits only single ones")
        #expect(FileEditError.notSmaller.message(for: "a.jpg") == "a.jpg is already as small as Floe can make it")
        #expect(FileEditError.alreadySmall.message(for: "a.png") == "a.png is already that small")
        #expect(FileEditError.noSubject.message(for: "a.png") == "Nothing in a.png stands out from its background")
        #expect(FileEditError.unwritable.message(for: "a.png") == "Couldn't save a new file beside a.png")
        #expect(FileEditError.failed.message(for: "a.png") == "Floe couldn't edit a.png")
    }
}
