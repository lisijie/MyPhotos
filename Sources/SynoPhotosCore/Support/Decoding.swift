import Foundation

/// A decoding wrapper that accepts strings, numbers or booleans and exposes a
/// string representation. The Synology API is inconsistent about value types
/// between DSM versions, so being liberal here avoids hard decoding failures.
public struct LosslessString: Hashable, Sendable, Codable {
    public let value: String

    public init(_ value: String) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else if let double = try? container.decode(Double.self) {
            if double.rounded() == double {
                value = String(Int(double))
            } else {
                value = String(double)
            }
        } else if let bool = try? container.decode(Bool.self) {
            value = bool ? "true" : "false"
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected a losslessly string-convertible value"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

public extension KeyedDecodingContainer {
    func decodeLosslessStringIfPresent(forKey key: Key) -> String? {
        (try? decodeIfPresent(LosslessString.self, forKey: key))?.value
    }

    func decodeIntIfPresent(forKey key: Key) -> Int? {
        if let int = try? decodeIfPresent(Int.self, forKey: key) {
            return int
        }
        if let string = try? decodeIfPresent(String.self, forKey: key) {
            return Int(string)
        }
        if let double = try? decodeIfPresent(Double.self, forKey: key) {
            return Int(double)
        }
        return nil
    }

    func decodeDoubleIfPresent(forKey key: Key) -> Double? {
        if let double = try? decodeIfPresent(Double.self, forKey: key) {
            return double
        }
        if let string = try? decodeIfPresent(String.self, forKey: key) {
            return Double(string)
        }
        if let int = try? decodeIfPresent(Int.self, forKey: key) {
            return Double(int)
        }
        return nil
    }

    func decodeBoolIfPresent(forKey key: Key) -> Bool? {
        if let bool = try? decodeIfPresent(Bool.self, forKey: key) {
            return bool
        }
        if let int = try? decodeIfPresent(Int.self, forKey: key) {
            return int != 0
        }
        if let string = try? decodeIfPresent(String.self, forKey: key) {
            switch string.lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        }
        return nil
    }
}

/// Decodes either a single object or an array of objects into an array.
public struct FlexibleArray<Element: Decodable & Sendable>: Decodable, Sendable {
    public let elements: [Element]

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let array = try? container.decode([Element].self) {
            elements = array
        } else if let single = try? container.decode(Element.self) {
            elements = [single]
        } else {
            elements = []
        }
    }
}

public extension JSONDecoder {
    /// Decoder configured for Synology payloads.
    static func synology() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        return decoder
    }
}
