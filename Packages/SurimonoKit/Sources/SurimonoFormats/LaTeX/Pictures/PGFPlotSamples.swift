import Foundation

/// A bounded numeric PGF list, including a foreach-style ellipsis.
enum PGFPlotSamples {
    static func explicit(_ source: String, evaluate: (String) throws -> Double) throws -> [Double] {
        let limit = 2_000
        guard source.utf8.count <= 32_000 else { throw TikZError("plot samples") }
        let tokens = try TikZScanner.split(source.tikzUnbraced, at: ",")
        guard !tokens.isEmpty, tokens.count <= limit else { throw TikZError("plot samples") }
        var result: [Double] = []
        var index = 0
        var explicitNumbers: [Double] = []
        while index < tokens.count {
            let current = tokens[index]
            if current != "..." {
                guard !current.isEmpty, result.count < limit else { throw TikZError("plot samples") }
                let next = try evaluate(current)
                guard next.isFinite else { throw TikZError("plot samples") }
                result.append(next)
                explicitNumbers.append(next)
                if explicitNumbers.count > 2 { explicitNumbers.removeFirst() }
                index += 1
                continue
            }
            guard let a = explicitNumbers.last, index + 1 < tokens.count else {
                throw TikZError("plot samples: ellipsis")
            }
            let end = try evaluate(tokens[index + 1])
            let step = explicitNumbers.count == 2 ? a - explicitNumbers[0] : (end < a ? -1.0 : 1.0)
            let steps = floor((end - a) / step + 1e-10)
            guard steps.isFinite, steps >= 0, steps <= Double(limit - result.count) else {
                throw TikZError("plot samples: range")
            }
            let count = Int(steps)
            if count > 0 {
                for n in 1...count { result.append(a + Double(n) * step) }
            }
            // A following ellipsis must start from explicitly supplied numbers.
            explicitNumbers.removeAll(keepingCapacity: true)
            index += 2
        }
        return result
    }
}
