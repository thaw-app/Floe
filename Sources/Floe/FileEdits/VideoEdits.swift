//
//  VideoEdits.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// The edits of a video, each AVFoundation's own: its export presets write the smaller copy and the sound, and
/// its image generator gives the frames of a GIF.
nonisolated enum VideoEdits {
    /// The presets a smaller copy is tried with, the one that weighs least first. Both fit the picture in 1920
    /// by 1080 and leave a smaller one the size it is.
    static let smallerPresets = [AVAssetExportPresetHEVC1920x1080, AVAssetExportPreset1920x1080]
    /// How many pictures a second a GIF shows.
    static let gifFramesPerSecond = 12.0
    /// The longer side of a GIF, in pixels.
    static let gifLongerSide = 480
    /// The longest video a GIF is made of, in seconds. A GIF keeps every picture whole, so a longer one weighs
    /// more than the video it came from.
    static let gifLongest = 30.0

    /// Whether a file's name says it is a video. Nothing is read from the disk.
    static func isVideo(_ file: URL) -> Bool {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return false }
        return type.conforms(to: .movie) || type.conforms(to: .video)
    }

    /// A copy in HEVC that fits in 1920 by 1080, as MP4. Where HEVC cannot be written, H.264.
    @concurrent
    static func smaller(_ file: URL, into folder: URL) async throws -> URL {
        let output = folder.appendingPathComponent(FileEditOutput.smallerName(for: file)).appendingPathExtension("mp4")
        let asset = try await video(file)
        for preset in smallerPresets where await AVAssetExportSession.compatibility(ofExportPreset: preset, with: asset, outputFileType: .mp4) {
            try await export(asset, with: preset, to: output, as: .mp4)
            return output
        }
        throw FileEditError.unreadable
    }

    /// The video's sound alone, as M4A.
    @concurrent
    static func sound(of file: URL, into folder: URL) async throws -> URL {
        let asset = try await video(file)
        guard await (try? asset.loadTracks(withMediaType: .audio))?.isEmpty == false else { throw FileEditError.noSound }
        let output = folder.appendingPathComponent(file.deletingPathExtension().lastPathComponent).appendingPathExtension("m4a")
        try await export(asset, with: AVAssetExportPresetAppleM4A, to: output, as: .m4a)
        return output
    }

    /// The video as a GIF that plays over and over, a few pictures a second and small enough to send.
    @concurrent
    static func gif(of file: URL, into folder: URL) async throws -> URL {
        let asset = try await video(file)
        guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 else { throw FileEditError.unreadable }
        guard seconds <= gifLongest else { throw FileEditError.tooLong }
        let frames = max(1, Int((seconds * gifFramesPerSecond).rounded(.down)))
        let output = folder.appendingPathComponent(file.deletingPathExtension().lastPathComponent).appendingPathExtension("gif")
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frames, nil) else {
            throw FileEditError.unwritable
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: gifLongerSide, height: gifLongerSide)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / gifFramesPerSecond]] as CFDictionary
        for index in 0 ..< frames {
            let time = CMTime(seconds: Double(index) / gifFramesPerSecond, preferredTimescale: 600)
            guard let image = try? await generator.image(at: time).image else { throw FileEditError.unreadable }
            CGImageDestinationAddImage(destination, image, frame)
        }
        guard CGImageDestinationFinalize(destination) else { throw FileEditError.unwritable }
        return output
    }

    /// A file opened as a video. One with no picture, such as a recording of sound alone, is not one.
    private static func video(_ file: URL) async throws -> AVURLAsset {
        let asset = AVURLAsset(url: file)
        guard await (try? asset.loadTracks(withMediaType: .video))?.isEmpty == false else { throw FileEditError.unreadable }
        return asset
    }

    private static func export(_ asset: AVAsset, with preset: String, to output: URL, as type: AVFileType) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw FileEditError.unreadable }
        do {
            try await session.export(to: output, as: type)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.app.error("A video was not exported: \((error as NSError).domain) \((error as NSError).code)")
            throw FileEditError.unwritable
        }
    }
}
