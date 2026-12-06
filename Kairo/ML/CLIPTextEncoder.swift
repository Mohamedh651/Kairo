import Foundation
import CoreML

/// Wraps the MobileCLIP-S2 text encoder Core ML model plus the CLIP BPE tokenizer.
// Explicitly nonisolated: called from a background Task when running search,
// so it can't be pinned to the main actor.
nonisolated final class CLIPTextEncoder {
    private let model: MLModel
    private let tokenizer: BPETokenizer
    private let inputName = "text"
    private let outputName = "final_emb_1"
    private let contextLength = 77

    init() throws {
        guard let modelURL = Bundle.main.url(forResource: "mobileclip_s2_text", withExtension: "mlmodelc") else {
            throw CLIPError.modelLoadFailed("mobileclip_s2_text.mlmodelc not found in bundle")
        }
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        self.model = try MLModel(contentsOf: modelURL, configuration: config)

        guard let vocabURL = Bundle.main.url(forResource: "vocab", withExtension: "json"),
              let mergesURL = Bundle.main.url(forResource: "merges", withExtension: "txt") else {
            throw CLIPError.modelLoadFailed("Tokenizer vocab.json/merges.txt not found in bundle")
        }
        self.tokenizer = try BPETokenizer(mergesAt: mergesURL, vocabularyAt: vocabURL)
    }

    /// Encodes a natural-language search query into a 512-dim, L2-normalized CLIP embedding.
    func embed(query: String) throws -> [Float] {
        var (_, tokenIDs) = tokenizer.tokenize(input: query, minCount: contextLength)

        // CLIP's context length is fixed at 77 tokens; truncate long queries and make sure
        // the sequence still ends with <|endoftext|>, matching CLIP's own truncation convention.
        if tokenIDs.count > contextLength {
            tokenIDs = Array(tokenIDs.prefix(contextLength - 1))
            if let eotID = tokenizer.tokenID(for: "<|endoftext|>") {
                tokenIDs.append(eotID)
            }
        }

        let inputArray = try MLMultiArray(shape: [1, NSNumber(value: contextLength)], dataType: .int32)
        for i in 0..<contextLength {
            inputArray[i] = NSNumber(value: tokenIDs[i])
        }

        let input = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(multiArray: inputArray)])

        let output: MLFeatureProvider
        do {
            output = try model.prediction(from: input)
        } catch {
            throw CLIPError.predictionFailed("Text encoder prediction failed: \(error)")
        }

        guard let multiArray = output.featureValue(for: outputName)?.multiArrayValue else {
            throw CLIPError.invalidOutput
        }

        return VectorMath.l2Normalized(VectorMath.toFloatArray(multiArray))
    }
}
