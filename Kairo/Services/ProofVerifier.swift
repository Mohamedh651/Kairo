import Foundation
import UIKit
import Vision
import CoreImage

struct PhotoCheck {
    enum Problem { case tooDark, looksLikeSlacking }
    let passed: Bool
    /// 0–1: how strongly the photo matches the block's topic.
    let confidence: Double
    let problem: Problem?
}

/// Checks a proof photo on the phone with Apple's Vision image classifier.
/// It rejects photos that are too dark, or that look like a bed, couch, or TV
/// with nothing related to the block in them. Everything else passes.
actor ProofVerifier {
    static let shared = ProofVerifier()

    /// Things that usually mean "not working on it".
    private let slacking: Set<String> = ["bed", "bedding", "bedroom", "pillow", "sofa", "television", "screenshot", "night_sky"]

    /// Block-title words → things Vision might see when you're doing it.
    private let topics: [(words: [String], labels: Set<String>)] = [
        (["study", "homework", "hw", "class", "lecture", "exam", "test", "math", "notes", "essay", "write",
          "writing", "code", "coding", "work", "project", "assignment", "lab", "dsa", "alg", "school"],
         ["book", "bookshelf", "document", "desk", "computer", "computer_keyboard", "computer_monitor",
          "computer_mouse", "laptop", "pen", "whiteboard", "classroom", "office_supplies", "newspaper"]),
        (["read", "reading", "book", "pages"], ["book", "bookshelf", "document", "newspaper"]),
        (["gym", "workout", "lift", "lifting", "exercise", "run", "running", "fitness", "train", "cardio", "yoga"],
         ["dumbbell", "sports_equipment", "sport", "treadmill", "shoes", "gymnastics", "weight_scale"]),
        (["clean", "cleaning", "chores", "laundry", "dishes", "tidy", "room"],
         ["broom", "vacuum", "laundry_machine", "kitchen_sink", "dishwasher", "kitchen", "kitchen_room"]),
        (["cook", "cooking", "meal", "lunch", "dinner", "breakfast", "prep"],
         ["kitchen", "kitchen_countertop", "kitchen_oven", "kitchen_room", "food", "cookware", "pot_cooking"]),
        (["music", "practice", "guitar", "piano", "sing", "band"], ["guitar", "piano", "musical_instrument", "music"]),
    ]

    private let ciContext = CIContext(options: [.workingColorSpace: NSNull()])

    func preload() {}

    func check(_ image: UIImage, against title: String) -> PhotoCheck {
        guard let cg = image.normalizedCGImage() else {
            return PhotoCheck(passed: true, confidence: 0, problem: nil)
        }
        if brightness(of: cg) < 0.07 {
            return PhotoCheck(passed: false, confidence: 0, problem: .tooDark)
        }

        let request = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: cg).perform([request])
        } catch {
            return PhotoCheck(passed: true, confidence: 0, problem: nil)
        }
        let seen = Dictionary((request.results ?? []).map { ($0.identifier, Double($0.confidence)) },
                              uniquingKeysWith: max)

        let expected = expectedLabels(for: title)
        let topicScore = expected.map { seen[$0] ?? 0 }.max() ?? 0
        let slackScore = slacking.map { seen[$0] ?? 0 }.max() ?? 0

        if slackScore >= 0.35 && topicScore < 0.1 {
            return PhotoCheck(passed: false, confidence: topicScore, problem: .looksLikeSlacking)
        }
        return PhotoCheck(passed: true, confidence: topicScore, problem: nil)
    }

    /// Labels that fit the block title, plus any label named in the title itself.
    private func expectedLabels(for title: String) -> Set<String> {
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        var out = Set<String>()
        for t in topics where !words.isDisjoint(with: t.words) { out.formUnion(t.labels) }
        out.formUnion(words.filter { $0.count > 2 })
        return out
    }

    /// Average brightness, 0 (black) to 1 (white).
    private func brightness(of cg: CGImage) -> Double {
        let input = CIImage(cgImage: cg)
        guard let filter = CIFilter(name: "CIAreaAverage",
                                    parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]),
              let output = filter.outputImage else { return 1 }
        var px = [UInt8](repeating: 0, count: 4)
        ciContext.render(output, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                         format: .RGBA8, colorSpace: nil)
        return (0.299 * Double(px[0]) + 0.587 * Double(px[1]) + 0.114 * Double(px[2])) / 255
    }
}

extension UIImage {
    /// Applies the photo's orientation so the classifier sees it upright.
    nonisolated func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let r = UIGraphicsImageRenderer(size: size)
        return r.image { _ in draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    nonisolated func proofJPEG() -> Data? {
        let maxSide: CGFloat = 1280
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let resized = UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: 0.7)
    }
}
