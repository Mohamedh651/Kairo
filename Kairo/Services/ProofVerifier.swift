import Foundation
import UIKit

struct PhotoCheck {
    let passed: Bool
    let confidence: Double
    let modelAvailable: Bool
}

/// Checks that a proof photo matches the block, using on-device MobileCLIP.
actor ProofVerifier {
    static let shared = ProofVerifier()

    private var image: CLIPImageEncoder?
    private var text: CLIPTextEncoder?
    private var loadFailed = false

    /// Scenes that usually mean "not working on it".
    private let distractors = [
        "a photo of a bed", "a photo of a pillow and blanket", "a photo of a ceiling",
        "a photo of a floor", "a photo of a blank wall", "a very dark photo",
        "a photo of a TV screen", "a blurry photo of nothing", "a photo of a person lying in bed",
    ]

    func preload() { load() }

    func check(_ uiImage: UIImage, against title: String) -> PhotoCheck {
        load()
        guard let image, let text, let cg = uiImage.normalizedCGImage() else {
            return PhotoCheck(passed: true, confidence: 0, modelAvailable: false)
        }
        do {
            let img = try image.embed(cgImage: cg)
            let targets = ["a photo of \(title)", "a photo of someone \(title.lowercased())"]
            let prompts = targets + distractors
            let sims = try prompts.map { p -> Double in
                let t = try text.embed(query: p)
                return Double(zip(img, t).reduce(0) { $0 + $1.0 * $1.1 })
            }
            // softmax with CLIP's usual temperature
            let logits = sims.map { $0 * 100 }
            let m = logits.max() ?? 0
            let exps = logits.map { exp($0 - m) }
            let sum = exps.reduce(0, +)
            let targetProb = exps.prefix(targets.count).reduce(0, +) / sum
            let bestIsTarget = (sims.firstIndex(of: sims.max() ?? 0) ?? 99) < targets.count
            return PhotoCheck(passed: bestIsTarget || targetProb >= 0.3, confidence: targetProb, modelAvailable: true)
        } catch {
            return PhotoCheck(passed: true, confidence: 0, modelAvailable: false)
        }
    }

    private func load() {
        guard image == nil, !loadFailed else { return }
        do {
            image = try CLIPImageEncoder()
            text = try CLIPTextEncoder()
        } catch {
            loadFailed = true
            print("Lumro: CLIP unavailable: \(error)")
        }
    }
}

extension UIImage {
    /// Applies the photo's orientation so CLIP sees it upright.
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
