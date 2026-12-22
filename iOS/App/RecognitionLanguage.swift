import Foundation

public enum RecognitionLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case chineseMandarin
    case englishUS

    public var id: String { rawValue }

    public var localeIdentifier: String {
        switch self {
        case .chineseMandarin: return "zh-CN"
        case .englishUS: return "en-US"
        }
    }

    public var displayName: String {
        switch self {
        case .chineseMandarin: return "中文（普通话）"
        case .englishUS: return "English (US)"
        }
    }

    public var shortName: String {
        switch self {
        case .chineseMandarin: return "中文"
        case .englishUS: return "英文"
        }
    }
}
