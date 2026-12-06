import Foundation
import CoreML
import CoreGraphics
import Vision

enum CLIPError: Error {
    case modelLoadFailed(String)
    case predictionFailed(String)
    case invalidOutput
}

/// Wraps the MobileCLIP-S2 image encoder Core ML model.
// Explicitly nonisolated: this must be safely callable from background tasks
// (PhotoIndexer runs it off the main thread so indexing doesn't freeze the UI),
// regardless of the module's default main-actor isolation setting.
nonisolated final class CLIPImageEncoder {
    private let model: MLModel
    private let inputName = "image"
    private let outputName = "final_emb_1"

    init() throws {
        // Xcode compiles bundled .mlpackage resources into .mlmodelc at build time —
        // the raw .mlpackage does not exist in the shipped app bundle, only the compiled form.
        guard let url = Bundle.main.url(forResource: "mobileclip_s2_image", withExtension: "mlmodelc") else {
            throw CLIPError.modelLoadFailed("mobileclip_s2_image.mlmodelc not found in bundle")
        }
        let config = MLModelConfiguration()
        // The Simulator has no real Neural Engine and its GPU passthrough for Core ML
        // is unreliable — .all can make model loading extremely slow or hang there.
        // Real devices get the fast accelerated path; Simulator falls back to CPU.
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        self.model = try MLModel(contentsOf: url, configuration: config)
    }

    /// Encodes an image into a 512-dim, L2-normalized CLIP embedding.
    func embed(cgImage: CGImage) throws -> [Float] {
        guard let constraint = model.modelDescription.inputDescriptionsByName[inputName]?.imageConstraint else {
            throw CLIPError.modelLoadFailed("Missing image input constraint on model")
        }

        let featureValue = try MLFeatureValue(
            cgImage: cgImage,
            constraint: constraint,
            options: [.cropAndScale: VNImageCropAndScaleOption.centerCrop.rawValue]
        )
        let input = try MLDictionaryFeatureProvider(dictionary: [inputName: featureValue])

        let output: MLFeatureProvider
        do {
            output = try model.prediction(from: input)
        } catch {
            throw CLIPError.predictionFailed("Image encoder prediction failed: \(error)")
        }

        guard let multiArray = output.featureValue(for: outputName)?.multiArrayValue else {
            throw CLIPError.invalidOutput
        }

        return VectorMath.l2Normalized(VectorMath.toFloatArray(multiArray))
    }
}
