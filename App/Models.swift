import Foundation

struct SimIdentity: Hashable {
    let carrierName: String
    let isoCountryCode: String
    let mobileCountryCode: String
    let mobileNetworkCode: String
}

struct Profile: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let locale: String
    let timeZone: String
    let sim: SimIdentity

    /// 语言码取自 locale，例如 en_US -> en，ja_JP -> ja
    var language: String {
        return String(locale.prefix(2)).lowercased()
    }

    static let all: [Profile] = [
        Profile(id: "us", name: "United States", region: "US", locale: "en_US", timeZone: "America/New_York",
                sim: SimIdentity(carrierName: "T-Mobile", isoCountryCode: "us",
                                 mobileCountryCode: "310", mobileNetworkCode: "260")),
        Profile(id: "jp", name: "Japan", region: "JP", locale: "ja_JP", timeZone: "Asia/Tokyo",
                sim: SimIdentity(carrierName: "NTT DOCOMO", isoCountryCode: "jp",
                                 mobileCountryCode: "440", mobileNetworkCode: "10")),
        Profile(id: "kr", name: "South Korea", region: "KR", locale: "ko_KR", timeZone: "Asia/Seoul",
                sim: SimIdentity(carrierName: "SK Telecom", isoCountryCode: "kr",
                                 mobileCountryCode: "450", mobileNetworkCode: "05")),
        Profile(id: "gb", name: "United Kingdom", region: "GB", locale: "en_GB", timeZone: "Europe/London",
                sim: SimIdentity(carrierName: "EE", isoCountryCode: "gb",
                                 mobileCountryCode: "234", mobileNetworkCode: "30")),
        Profile(id: "sg", name: "Singapore", region: "SG", locale: "en_SG", timeZone: "Asia/Singapore",
                sim: SimIdentity(carrierName: "Singtel", isoCountryCode: "sg",
                                 mobileCountryCode: "525", mobileNetworkCode: "01")),
        Profile(id: "de", name: "Germany", region: "DE", locale: "de_DE", timeZone: "Europe/Berlin",
                sim: SimIdentity(carrierName: "Telekom.de", isoCountryCode: "de",
                                 mobileCountryCode: "262", mobileNetworkCode: "01")),
        Profile(id: "fr", name: "France", region: "FR", locale: "fr_FR", timeZone: "Europe/Paris",
                sim: SimIdentity(carrierName: "Orange F", isoCountryCode: "fr",
                                 mobileCountryCode: "208", mobileNetworkCode: "01")),
        Profile(id: "ca", name: "Canada", region: "CA", locale: "en_CA", timeZone: "America/Toronto",
                sim: SimIdentity(carrierName: "Rogers", isoCountryCode: "ca",
                                 mobileCountryCode: "302", mobileNetworkCode: "720")),
        Profile(id: "au", name: "Australia", region: "AU", locale: "en_AU", timeZone: "Australia/Sydney",
                sim: SimIdentity(carrierName: "Telstra", isoCountryCode: "au",
                                 mobileCountryCode: "505", mobileNetworkCode: "01")),
    ]
}
