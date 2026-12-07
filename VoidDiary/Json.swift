import Foundation

typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String {
        if let s = self[k] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = self[k] as? NSNumber { return n.stringValue }
        return ""
    }

    func int64(_ k: String) -> Int64 {
        if let n = self[k] as? NSNumber { return n.int64Value }
        if let s = self[k] as? String, let n = Int64(s) { return n }
        return 0
    }

    func int(_ k: String, _ def: Int = 0) -> Int {
        if let n = self[k] as? NSNumber { return n.intValue }
        if let s = self[k] as? String, let n = Int(s) { return n }
        return def
    }

    func bool(_ k: String) -> Bool {
        if let b = self[k] as? Bool { return b }
        if let n = self[k] as? NSNumber { return n.boolValue }
        if let s = self[k] as? String { return s == "true" || s == "Y" || s == "1" }
        return false
    }

    func obj(_ k: String) -> JSON? { self[k] as? JSON }

    func arr(_ k: String) -> [JSON] {
        if let a = self[k] as? [Any] { return a.compactMap { $0 as? JSON } }
        return []
    }
}

func jsonList(_ root: Any?, _ keys: [String]) -> [JSON] {
    if let a = root as? [Any] { return a.compactMap { $0 as? JSON } }
    guard let d = root as? JSON else { return [] }
    for k in keys + ["payload", "data", "items", "response"] {
        if d[k] is [Any] { return d.arr(k) }
    }
    for k in ["payload", "data", "response"] {
        if let inner = d.obj(k) {
            let r = jsonList(inner, keys)
            if !r.isEmpty { return r }
        }
    }
    return []
}

func jwtPayload(_ token: String) -> JSON? {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false)
    if parts.count < 2 { return nil }
    var b = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while b.count % 4 != 0 { b += "=" }
    guard let data = Data(base64Encoded: b),
          let obj = try? JSONSerialization.jsonObject(with: data) as? JSON else { return nil }
    return obj
}

func looksValidToken(_ t: String?) -> Bool {
    guard let t = t, t.split(separator: ".", omittingEmptySubsequences: false).count >= 3 else { return false }
    guard let p = jwtPayload(t) else { return false }
    let exp = p.int64("exp")
    if exp == 0 { return true }
    return Double(exp) > Date().timeIntervalSince1970
}

func urlEnc(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
}

func teacherName(_ t: JSON?) -> String {
    guard let t = t else { return "" }
    let last = t.str("last_name")
    let first = t.str("first_name")
    let mid = t.str("middle_name")
    var s = last
    if let f = first.first { s += (s.isEmpty ? "" : " ") + String(f) + "." }
    if let m = mid.first { s += String(m) + "." }
    return s
}
