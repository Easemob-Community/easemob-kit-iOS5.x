import Foundation

/// Errors thrown by kit operations.
public enum KitError: Error, Sendable {
    case cancelled
    case notRegistered(String)
}
