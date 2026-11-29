// Guarded access to Objective-C members that are not in the public SDK, so a missing method never crashes the app.
import Foundation
import ObjectiveC

enum Runtime {
    static func load(_ framework: String) {
        for base in ["/System/Library/PrivateFrameworks", "/System/Library/Frameworks"] {
            _ = dlopen("\(base)/\(framework).framework/\(framework)", RTLD_NOW)
        }
    }

    static func methods(of cls: AnyClass, matching words: [String] = []) -> [String] {
        var count: UInt32 = 0
        guard let list = class_copyMethodList(cls, &count) else { return [] }
        defer { free(list) }
        var names: [String] = []
        for i in 0..<Int(count) {
            let name = NSStringFromSelector(method_getName(list[i]))
            let low = name.lowercased()
            if name.hasPrefix(".") || name.hasPrefix("_") { continue }
            if words.isEmpty || words.contains(where: { low.contains($0) }) { names.append(name) }
        }
        return names.sorted()
    }

    static func responds(_ object: NSObject, _ name: String) -> Bool {
        object.responds(to: NSSelectorFromString(name))
    }

    static func value(_ object: NSObject, _ key: String) -> Any? {
        let selector = NSSelectorFromString(key)
        guard object.responds(to: selector), let method = class_getInstanceMethod(type(of: object), selector) else { return nil }
        guard method_getNumberOfArguments(method) == 2 else { return nil }
        let raw = method_copyReturnType(method)
        defer { free(raw) }
        guard let code = String(cString: raw).first, "cCiIsSlLqQfdB@".contains(code) else { return nil }
        return object.value(forKey: key)
    }

    static func number(_ object: NSObject, _ key: String) -> Int? {
        (value(object, key) as? NSNumber)?.intValue
    }

    static func flag(_ object: NSObject, _ key: String) -> Bool {
        (value(object, key) as? NSNumber)?.boolValue ?? false
    }

    @discardableResult
    static func set(_ object: NSObject, _ key: String, _ value: Any) -> Bool {
        let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        guard object.responds(to: NSSelectorFromString(setter)) else { return false }
        object.setValue(value, forKey: key)
        return true
    }

    static func describe(_ object: NSObject, keys: [String]) -> String {
        keys.compactMap { key in
            guard let v = value(object, key) else { return nil }
            return "\(key)=\(String(describing: v).replacingOccurrences(of: "\n", with: " "))"
        }.joined(separator: " | ")
    }
}
