import Foundation

/// A named intent with typed payload.
public struct Intent<Payload: Sendable>: Sendable {
    public let name: String
    public init(_ name: String) {
        self.name = name
    }
}
