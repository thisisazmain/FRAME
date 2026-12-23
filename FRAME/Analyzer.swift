import Foundation
import AVFoundation
import Vision
import AppKit
import CoreImage

struct ClipMetadata {
    var duration: Double = 0
    var width: Int = 0
    var height: Int = 0
    var fps: Double = 0
}

/// Sendable so it can cross from the detached analysis task to the store.
struct AnalysisResult: Sendable {
    var category: String = "other"
    var tags: [String] = []
    var subject: String?
    var place: String?
    var shotType: String?
    var confidence: Double = 0
    // v0.2.0 AI fields (empty when only Vision ran).
    var action: String?
    var objects: [String] = []
    var clipDescription: String?
    var usedAI: Bool = false
    var aiError: String?
}

/// How many frames analysis looks at. First pass (Organize Now) is
/// quick: 4 frames. Re-analyze is the deeper look the user asked for
/// when a name is wrong: 9 frames spread across the whole clip, so
/// the AI sees more of what happens before naming it again.
enum AnalysisDepth {
    case standard
    case deep

    var frameCount: Int {
        switch self {
        case .standard: return 4
        case .deep: return 9
        }
    }

    /// Sample positions as fractions of the clip duration, in order.
    var fractions: [Double] {
        switch self {
        case .standard:
            return [0.15, 0.40, 0.65, 0.90]
        case .deep:
            return (0..<9).map { 0.05 + Double($0) * 0.1125 }
        }
    }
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

    /// Extracts frames spread across the clip: 4 on the first pass,
    /// 9 on a deeper re-analyze. Very short clips get one frame.
    static func sampleFrames(of url: URL, duration: Double,
                             depth: AnalysisDepth = .standard) -> [CGImage] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let fractions: [Double] = duration > 1 ? depth.fractions : [0.5]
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
    /// Camera movement is not guessed from Vision labels: still-frame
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
        result.tags = Naming.searchTags(modelTags: topLabels, action: nil,
                                        objects: [], shotAngle: nil,
                                        place: nil)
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


    // MARK: - Contact sheet for AI naming

    /// Combines frames into one contact sheet (1280x720, the size
    /// proven with the on-device model), in clip order, left to
    /// right, top to bottom: 2x2 for the standard 4 frames, 3x3
    /// for the deeper 9-frame re-analyze. One sheet = one image
    /// attachment, so the deeper look stays inside the model's
    /// context limit; each cell is smaller, but the AI sees the
    /// action across more of the clip. Dark/log frames are lifted
    /// first so the model can read them.
    static func contactSheet(frames: [CGImage]) -> CGImage? {
        guard !frames.isEmpty else { return nil }
        let columns = frames.count > 4 ? 3 : 2
        let rows = frames.count > 4 ? 3 : 2
        let width = 1280
        let height = 720
        let cellW = width / columns
        let cellH = height / rows
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // CGContext origin is bottom-left; frame 0 goes top-left.
        for (index, frame) in frames.prefix(columns * rows).enumerated() {
            let lifted = liftDarkFrame(frame)
            let column = index % columns
            let rowFromTop = index / columns
            let originY = height - (rowFromTop + 1) * cellH
            let cell = CGRect(x: column * cellW, y: originY,
                              width: cellW, height: cellH)
            context.saveGState()
            context.clip(to: cell)
            context.draw(lifted, in: aspectFillRect(imageSize: CGSize(
                width: lifted.width, height: lifted.height), in: cell))
            context.restoreGState()
        }
        return context.makeImage()
    }

    private static func aspectFillRect(imageSize: CGSize, in rect: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return rect }
        let scale = max(rect.width / imageSize.width, rect.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    /// Mild exposure/gamma lift, stronger the darker the frame is.
    /// Flat S-Log and low-light frames become readable; bright frames
    /// are left almost untouched. Analysis-only: files are never changed.
    static func liftDarkFrame(_ frame: CGImage) -> CGImage {
        let luminance = averageLuminance(of: frame)
        guard luminance < 0.45 else { return frame }
        let ev = luminance < 0.15 ? 1.2 : (luminance < 0.30 ? 0.8 : 0.45)
        let input = CIImage(cgImage: frame)
        guard let exposure = CIFilter(name: "CIExposureAdjust") else { return frame }
        exposure.setValue(input, forKey: kCIInputImageKey)
        exposure.setValue(ev, forKey: kCIInputEVKey)
        guard let exposed = exposure.outputImage,
              let gamma = CIFilter(name: "CIGammaAdjust") else { return frame }
        gamma.setValue(exposed, forKey: kCIInputImageKey)
        gamma.setValue(0.75, forKey: "inputPower")
        guard let output = gamma.outputImage else { return frame }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(output, from: output.extent) ?? frame
    }

    private static func averageLuminance(of frame: CGImage) -> Double {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size * 4, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0.5 }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: size, height: size))
        var total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            total += (0.299 * Double(pixels[i])
                      + 0.587 * Double(pixels[i + 1])
                      + 0.114 * Double(pixels[i + 2])) / 255.0
        }
        return total / Double(size * size)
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
