import Foundation

/// A typed, named operation key.
public struct Op<Input: Sendable, Output: Sendable>: Sendable {
    public let name: String
    public init(_ name: String) {
        self.name = name
    }
}
