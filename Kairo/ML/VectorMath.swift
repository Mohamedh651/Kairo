import CoreML
import Accelerate

nonisolated enum VectorMath {
    static func toFloatArray(_ multiArray: MLMultiArray) -> [Float] {
        if multiArray.dataType == .float32, let ptr = try? UnsafeBufferPointer<Float>(multiArray) {
            return Array(ptr)
        }
        let count = multiArray.count
        var values = [Float](repeating: 0, count: count)
        for i in 0..<count {
            values[i] = multiArray[i].floatValue
        }
        return values
    }

    static func l2Normalized(_ values: [Float]) -> [Float] {
        var input = values
        let count = vDSP_Length(values.count)
        var sumSquares: Float = 0
        vDSP_svesq(&input, 1, &sumSquares, count)
        let norm = sqrt(sumSquares)
        guard norm > 0 else { return values }
        var divisor = norm
        var result = [Float](repeating: 0, count: values.count)
        vDSP_vsdiv(&input, 1, &divisor, &result, 1, count)
        return result
    }
}
