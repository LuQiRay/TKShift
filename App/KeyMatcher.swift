import Foundation

enum KeyKind: String, Codable {
    case simMcc
    case simMnc
    case simIso
    case simCarrier
    case region
    case locale
    case language
    case timeZone
}

/// 纯规则匹配，无正则。只在「键名 + 当前值形态」同时像目标语义时才命中，避免误伤 TikTok 其它缓存。
enum KeyMatcher {
    private static let simScopes = ["sim", "carrier", "imsi", "iccid", "telephony", "operator", "network", "subscriber"]

    static func kind(forKey key: String, currentValue: Any?) -> KeyKind? {
        let k = key.lowercased()
        let value = (currentValue as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let simScoped = simScopes.contains { k.contains($0) }

        if k.contains("mcc") {
            return (simScoped || k == "mcc" || k.hasSuffix("_mcc")) ? .simMcc : nil
        }
        if k.contains("mnc") {
            return (simScoped || k == "mnc" || k.hasSuffix("_mnc")) ? .simMnc : nil
        }
        if simScoped && k.contains("iso") { return .simIso }
        if simScoped && k.contains("country") { return .simIso }
        if (k.contains("carrier") || k.contains("operator") || k.contains("spn"))
            && (k.contains("name") || k == "carrier" || k == "operator"
                || k.hasSuffix("_carrier") || k.hasSuffix("_operator")) {
            return .simCarrier
        }
        if k.contains("timezone") || k.contains("time_zone") || (k.contains("tz") && k.count <= 12) {
            if let v = value, v.contains("/"), v.count >= 3, v.count <= 40 { return .timeZone }
            return nil
        }
        if k.contains("locale") {
            if let v = value, (v.contains("_") || v.contains("-")), v.count >= 4, v.count <= 11 { return .locale }
            return nil
        }
        if k.contains("language") || k.hasSuffix("_lang") || k == "lang" {
            if let v = value, v.count == 2 || v.count == 5 { return .language }
            return nil
        }
        if k.contains("region") || k.contains("country") || k.contains("storefront") {
            if let v = value, v.count == 2, v.allSatisfy({ $0.isLetter }) { return .region }
            if k.contains("region")
                && (k.hasPrefix("app_") || k.hasPrefix("store_") || k.hasPrefix("user_") || k.hasSuffix("_region_code")) {
                if let v = value, v.count == 2 { return .region }
            }
        }
        return nil
    }

    static func replacement(for kind: KeyKind, currentValue: Any?, profile: Profile) -> String {
        switch kind {
        case .simMcc:
            return profile.sim.mobileCountryCode
        case .simMnc:
            return profile.sim.mobileNetworkCode
        case .simIso:
            if let v = currentValue as? String, v.count == 2, v == v.uppercased() {
                return profile.region
            }
            return profile.sim.isoCountryCode
        case .simCarrier:
            return profile.sim.carrierName
        case .region:
            if let v = currentValue as? String, v.count == 2, v == v.lowercased() {
                return profile.region.lowercased()
            }
            return profile.region
        case .locale:
            if let v = currentValue as? String, v.contains("-") {
                return profile.locale.replacingOccurrences(of: "_", with: "-")
            }
            return profile.locale
        case .language:
            return profile.language
        case .timeZone:
            return profile.timeZone
        }
    }
}
