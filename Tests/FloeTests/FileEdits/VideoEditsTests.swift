//
//  VideoEditsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AVFoundation
@testable import Floe
import Foundation
import ImageIO
import Testing

extension PictureFolder {
    /// Writes a video whose every picture has detail in every pixel, so it weighs what its bit rate lets it.
    /// `times` are when each picture shows, in seconds; the last one ends the video.
    @discardableResult
    func writeVideo(_ name: String, times: [Double] = stride(from: 0, through: 1, by: 1.0 / 12).map(\.self), sound: Bool = false) async throws -> URL {
        let file = url.appendingPathComponent(sound ? "silent-\(name)" : name)
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 360,
        ])
        writer.add(input)
        try #require(writer.startWriting(), "\(String(describing: writer.error))")
        writer.startSession(atSourceTime: .zero)
        var generator = SystemRandomNumberGenerator()
        for time in times.dropLast() {
            let pool = try #require(adaptor.pixelBufferPool)
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            let buffer = try #require(made)
            CVPixelBufferLockBaseAddress(buffer, [])
            let bytes = try #require(CVPixelBufferGetBaseAddress(buffer)).bindMemory(to: UInt64.self, capacity: CVPixelBufferGetDataSize(buffer) / 8)
            for index in 0 ..< CVPixelBufferGetDataSize(buffer) / 8 {
                bytes[index] = generator.next()
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            // A writer that failed is never ready again, and one that stalls must not hold the suite up.
            for _ in 0 ..< 2000 where !input.isReadyForMoreMediaData && writer.status == .writing {
                try await Task.sleep(for: .milliseconds(5))
            }
            try #require(input.isReadyForMoreMediaData, "\(String(describing: writer.error))")
            try #require(adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)), "\(String(describing: writer.error))")
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: times.last ?? 0, preferredTimescale: 600))
        await writer.finishWriting()
        try #require(writer.status == .completed, "\(String(describing: writer.error))")
        return try await sound ? addSound(to: file, as: name) : file
    }

    /// Writes a video again with a second of a tone beside its pictures.
    private func addSound(to video: URL, as name: String) async throws -> URL {
        let tone = url.appendingPathComponent("tone.caf")
        do {
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
            let audio = try AVAudioFile(forWriting: tone, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
            buffer.frameLength = 44100
            let samples = try #require(buffer.floatChannelData)[0]
            for index in 0 ..< 44100 {
                samples[index] = sin(Float(index) * 0.06) * 0.2
            }
            try audio.write(from: buffer)
        }
        let composition = AVMutableComposition()
        for (file, kind) in [(video, AVMediaType.video), (tone, .audio)] {
            let asset = AVURLAsset(url: file)
            let track = try #require(try await asset.loadTracks(withMediaType: kind).first)
            let range = try await CMTimeRange(start: .zero, duration: asset.load(.duration))
            try #require(composition.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)).insertTimeRange(range, of: track, at: .zero)
        }
        let output = url.appendingPathComponent(name)
        try await #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)).export(to: output, as: .mov)
        try FileManager.default.removeItem(at: video)
        try FileManager.default.removeItem(at: tone)
        return output
    }
}

@MainActor
struct VideoEditsTests {
    private func tracks(of file: URL) async throws -> (video: Int, sound: Int) {
        let asset = AVURLAsset(url: file)
        return try await (asset.loadTracks(withMediaType: .video).count, asset.loadTracks(withMediaType: .audio).count)
    }

    @Test func aVideoIsKnownByItsName() {
        #expect(VideoEdits.isVideo(URL(fileURLWithPath: "/tmp/Clip.MOV")))
        #expect(VideoEdits.isVideo(URL(fileURLWithPath: "/tmp/Clip.mp4")))
        #expect(!VideoEdits.isVideo(URL(fileURLWithPath: "/tmp/Song.m4a")))
        #expect(!VideoEdits.isVideo(URL(fileURLWithPath: "/tmp/Clip.gif")), "a GIF is a picture file")
        #expect(!VideoEdits.isVideo(URL(fileURLWithPath: "/tmp/Clip")))
    }

    @Test func aVideoHasItsOwnEdits() {
        let host = ActionHost(showHUD: { _ in }, dismiss: {})
        let rows = FileEditActions.actions(for: URL(fileURLWithPath: "/tmp/Clip.mov"), host: host)
        #expect(rows.map(\.title) == ["Make Smaller", "Extract Sound", "Make GIF"])
        #expect(rows.map(\.id) == [.makeSmaller, .extractSound, .makeGIF])
    }

    @Test func madeSmallerAVideoStillPlaysAndTheOriginalIsLeftAsItWas() async throws {
        let folder = try PictureFolder()
        let clip = try await folder.writeVideo("Clip.mov")
        let original = try Data(contentsOf: clip)

        let result = try await FileEdit.smaller.run(on: clip)

        #expect(result.output.lastPathComponent == "Clip smaller.mp4")
        #expect(result.before == original.count && result.after < result.before)
        #expect(try Data(contentsOf: clip) == original)
        #expect(try await tracks(of: result.output).video == 1)
        #expect(folder.names == ["Clip smaller.mp4", "Clip.mov"])
    }

    @Test func theSoundOfAVideoIsWrittenAloneAndASilentOneHasNone() async throws {
        let folder = try PictureFolder()
        let clip = try await folder.writeVideo("Clip.mov", sound: true)
        let silent = try await folder.writeVideo("Silent.mov")

        let result = try await FileEdit.extractSound.run(on: clip)

        #expect(result.output.lastPathComponent == "Clip.m4a")
        let made = try await tracks(of: result.output)
        #expect(made.video == 0 && made.sound == 1)
        await #expect(throws: FileEditError.noSound) { try await FileEdit.extractSound.run(on: silent) }
        #expect(folder.names == ["Clip.m4a", "Clip.mov", "Silent.mov"])
        #expect(FileEditError.noSound.message(for: "Silent.mov") == "Silent.mov has no sound")
    }

    @Test func aGIFShowsTheWholeVideoAFewPicturesASecondAndPlaysOver() async throws {
        let folder = try PictureFolder()
        let clip = try await folder.writeVideo("Clip.mov")

        let result = try await FileEdit.makeGIF.run(on: clip)

        #expect(result.output.lastPathComponent == "Clip.gif")
        let source = try #require(CGImageSourceCreateWithURL(result.output as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 12, "a second at twelve pictures a second")
        let picture = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(picture[kCGImagePropertyPixelWidth] as? Int == 480)
        #expect(picture[kCGImagePropertyPixelHeight] as? Int == 270)
        let whole = try #require(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        #expect((whole[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount] as? Int == 0, "zero is for ever")
    }

    @Test func aVideoTooLongForAGIFIsNotMadeIntoOne() async throws {
        let folder = try PictureFolder()
        let long = try await folder.writeVideo("Long.mov", times: [0, 15, 31])

        await #expect(throws: FileEditError.tooLong) { try await FileEdit.makeGIF.run(on: long) }
        #expect(folder.names == ["Long.mov"])
        #expect(FileEditError.tooLong.message(for: "Long.mov") == "Long.mov is longer than 30 seconds, too long for a GIF")
    }

    @Test func aFileThatIsNoVideoIsNotRead() async throws {
        let folder = try PictureFolder()
        let fake = folder.url.appendingPathComponent("Fake.mp4")
        try Data("not a video".utf8).write(to: fake)

        for edit in [FileEdit.smaller, .extractSound, .makeGIF] {
            await #expect(throws: FileEditError.unreadable) { try await edit.run(on: fake) }
        }
        #expect(folder.names == ["Fake.mp4"])
    }

    @Test func anEditOfAVideoSaysItIsWorkingBeforeItSaysWhatCameOfIt() async {
        var said: [String] = []
        var host = ActionHost(showHUD: { said.append($0) }, dismiss: {})
        host.edit = { _, file in FileEditResult(output: file.deletingLastPathComponent().appendingPathComponent("Clip.gif"), before: 2_000_000, after: 900_000) }

        await FileEditActions.start(.makeGIF, as: .makeGIF, on: URL(fileURLWithPath: "/tmp/Clip.mov"), host: host).value

        #expect(said == ["Working on Clip.mov…", "Made Clip.gif, 2 MB → 900 kB"])
    }
}
