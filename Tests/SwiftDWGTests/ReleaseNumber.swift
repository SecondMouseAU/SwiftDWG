/// A release number, `major.minor.patch` and nothing else, compared as numbers.
struct ReleaseNumber: Comparable {
    let text: String
    let parts: [Int]

    /// The number from text of exactly three dot-separated runs of digits, or `nil`.
    init?(_ text: String) {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3 else { return nil }
        var parts: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty, piece.allSatisfy({ $0.isASCII && $0.isNumber }),
                let value = Int(piece)
            else { return nil }
            parts.append(value)
        }
        self.text = text
        self.parts = parts
    }

    static func < (lhs: ReleaseNumber, rhs: ReleaseNumber) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}
