import Foundation

/// Opens a blank mail draft to the developer. Asset amounts stay out of the message.
enum FeedbackMail {
    static let address = "suppers-lullaby-5e@icloud.com"

    static var url: URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [URLQueryItem(name: "subject", value: subject)]
        return parts.url
    }

    private static var subject: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        if version.isEmpty { return "Plumb 建議與反饋" }
        return "Plumb \(version) 建議與反饋"
    }
}
