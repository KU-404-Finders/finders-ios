import Foundation

/// Input rules shared with Android PasswordResetViewModel and the server (docs/android-password-reset.md).
enum PasswordResetRules {
    static let domain = "@konkuk.ac.kr"
    static let passwordRule = "영문과 숫자를 포함한 6~72자의 비밀번호를 입력해주세요."
    static let mismatch = "비밀번호가 일치하지 않습니다."
    static let resendCooldownSeconds = 60

    static func fullEmail(_ prefix: String) -> String {
        let value = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.lowercased().hasSuffix(domain) ? value : value + domain
    }
    static func isValidEmail(_ prefix: String) -> Bool {
        let value = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && !value.contains("@") && !value.contains(where: \.isWhitespace)
    }
    static func isValidCode(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy(\.isNumber)
    }
    /// ASCII letters and digits only, each at least once, 6 to 72 characters (BCrypt input limit).
    static func isValidPassword(_ password: String) -> Bool {
        password.range(of: "^(?=.*[A-Za-z])(?=.*[0-9])[A-Za-z0-9]{6,72}$", options: .regularExpression) != nil
    }
}

/// `POST /api/v1/auth/password-reset/verify` data.
struct PasswordResetToken: Decodable {
    let resetToken: String?
    let expiresInSeconds: Int?
}
