import Foundation

enum PocketSize: Equatable {
    case measuring, unavailable, bytes(Int64)

    @MainActor
    static func total(_ items: [PocketItem]) -> PocketSize {
        var result: Int64 = 0
        for item in items {
            guard let bytes = item.bytes else { return item.measuring ? .measuring : .unavailable }
            let sum = result.addingReportingOverflow(bytes)
            guard !sum.overflow else { return .unavailable }
            result = sum.partialValue
        }
        return .bytes(result)
    }

    var label: String {
        switch self {
        case .measuring: "Calculating…"
        case .unavailable: "Unknown"
        case .bytes(0): "0 bytes"
        case let .bytes(count): ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
        }
    }
}
