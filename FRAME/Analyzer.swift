import Foundation
import AVFoundation
import Vision
import AppKit

struct ClipMetadata {
    var duration: Double = 0
    var width: Int = 0
    var height: Int = 0
    var fps: Double = 0
}

struct AnalysisResult {
    var category: String = "other"
    var tags: [String] = []
    var subject: String?
    var place: String?
    var shotType: String?
    var confidence: Double = 0
}

enum Analyzer {
    static func metadata(of url: URL) async -> ClipMetadata {
        let asset = AVURLAsset(url: url)
        var result = ClipMetadata()
        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite { result.duration = seconds }
        }
        if let tracks = try? await asset.loadTracks(withMediaType: .video),
           let track = tracks.first {
            if let size = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let transformed = size.applying(transform)
                result.width = Int(abs(transformed.width))
                result.height = Int(abs(transformed.height))
            }
            if let rate = try? await track.load(.nominalFrameRate) {
                result.fps = Double(rate)
            }
        }
        return result
    }

    /// Extracts frames at 15%, 40%, 65% and 90% of the clip.
    static func sampleFrames(of url: URL, duration: Double) -> [CGImage] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let fractions: [Double] = duration > 1 ? [0.15, 0.40, 0.65, 0.90] : [0.5]
        var frames: [CGImage] = []
        for fraction in fractions {
            let time = CMTime(seconds: max(0.1, duration * fraction), preferredTimescale: 600)
            if let image = try? generator.copyCGImage(at: time, actualTime: nil) {
                frames.append(image)
            }
        }
        return frames
    }

    /// Vision classification labels aggregated across sampled frames.
    /// Camera movement is intentionally not guessed in v0.1.0: still-frame
    /// labels cannot prove movement, so it stays unknown and out of the name.
    static func analyze(frames: [CGImage]) -> AnalysisResult {
        var best: [String: Double] = [:]
        for frame in frames {
            let request = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(cgImage: frame, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continue
            }
            for observation in request.results ?? [] {
                let label = observation.identifier
                let confidence = Double(observation.confidence)
                if confidence > (best[label] ?? 0) {
                    best[label] = confidence
                }
            }
        }
        let ranked = best
            .filter { $0.value >= 0.02 }
            .sorted { $0.value > $1.value }
        let topLabels = Array(ranked.prefix(10).map { $0.key })

        var result = AnalysisResult()
        result.tags = topLabels.map { $0.replacingOccurrences(of: "_", with: " ") }
        result.category = CategoryMapper.category(for: topLabels)
        result.place = CategoryMapper.place(for: topLabels)
        result.shotType = CategoryMapper.shotType(for: topLabels)
        if let top = ranked.first {
            result.confidence = min(1.0, top.value)
            let subject = top.key.replacingOccurrences(of: "_", with: " ")
            // Generic scene words make poor subjects; leave subject empty then.
            let generic: Set<String> = ["outdoor", "indoor", "nature", "scene", "background"]
            if !generic.contains(top.key.lowercased()) {
                result.subject = subject
            }
        }
        return result
    }

    /// Saves a JPEG thumbnail into the cache directory. Returns the filename.
    static func saveThumbnail(frame: CGImage, clipID: UUID, cacheDirectory: URL) -> String? {
        let image = NSImage(cgImage: frame, size: NSSize(width: frame.width, height: frame.height))
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        else {
            return nil
        }
        let filename = "\(clipID.uuidString).jpg"
        let destination = cacheDirectory.appendingPathComponent(filename)
        do {
            try FileManager.default.createDirectory(at: cacheDirectory,
                                                    withIntermediateDirectories: true)
            try jpeg.write(to: destination, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }
}
