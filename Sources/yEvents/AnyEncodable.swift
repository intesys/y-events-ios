import Foundation

/// Encodes a value whose concrete type is not known.
public struct AnyEncodable: Encodable {
    public let value: Encodable

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try self.value.encode(to: &container)
    }

    public init(value: Encodable) {
        self.value = value
    }
}

extension Encodable {
    func encode(to container: inout SingleValueEncodingContainer) throws {
        try container.encode(self)
    }
}
