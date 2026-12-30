import Foundation
import Postbox

/// Marks an account record as hidden and holds what is needed to recognise its passcode. The passcode itself is not
/// stored: `value` is derived from it with a secret kept in the keychain (`PasscodeVerifier`).
public struct HiddenAccountAttribute: Codable, Equatable {
    public let id: String
    public let kind: String
    public let salt: Data
    public let iterations: Int32
    public let value: Data

    public init(id: String, kind: String, salt: Data, iterations: Int32, value: Data) {
        self.id = id
        self.kind = kind
        self.salt = salt
        self.iterations = iterations
        self.value = value
    }
}
