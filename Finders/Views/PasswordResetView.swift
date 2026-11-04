import SwiftUI

// Email → code → new password, as Android PasswordResetScreens.kt / PasswordResetViewModel.kt.
// The three server endpoints are public and never carry a login token.
private enum ResetColors {
    static let green = Color(red: 74 / 255, green: 103 / 255, blue: 65 / 255)
    static let line = Color(white: 217 / 255)
    static let gray = Color(white: 119 / 255)
    static let error = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
}

private func resetFont(_ size: CGFloat, _ weight: String = "Regular") -> Font {
    .custom("Pretendard-" + weight, size: size)
}

struct PasswordResetView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .email
    @State private var emailPrefix = ""
    @State private var code = ""
    @State private var password = ""
    @State private var passwordConfirm = ""
    @State private var passwordVisible = false
    @State private var resetToken: String?
    @State private var busy = false
    @State private var message: String?
    @State private var fieldErrors: [String: String] = [:]
    @State private var shouldRestart = false
    @State private var resendRemaining = 0
    @State private var cooldown: Task<Void, Never>?
    @FocusState private var focused: Field?
    private enum Step { case email, code, password, done }
    private enum Field { case email, code, password, confirm }

    private var email: String { PasswordResetRules.fullEmail(emailPrefix) }
    private var canContinue: Bool {
        guard !busy else { return false }
        switch step {
        case .email: return PasswordResetRules.isValidEmail(emailPrefix)
        case .code: return PasswordResetRules.isValidCode(code)
        case .password: return !password.isEmpty && !passwordConfirm.isEmpty
        case .done: return true
        }
    }
    private var title: String {
        switch step {
        case .email: return "비밀번호를 재설정할\n학교 이메일을 입력해주세요"
        case .code: return "이메일로 받은\n인증번호를 입력해주세요"
        case .password: return "새 비밀번호를\n입력해주세요"
        case .done: return "비밀번호가\n변경되었습니다"
        }
    }
    private var guide: String {
        switch step {
        case .email: return "가입된 이메일이라면 인증번호가 도착합니다. 메일함과 스팸함을 확인해 주세요."
        case .code: return "인증번호는 발급 후 5분간 유효합니다."
        case .password: return "영문과 숫자를 각각 포함한 6~72자로 설정해주세요."
        case .done: return "새 비밀번호로 다시 로그인해주세요."
        }
    }
    private var buttonTitle: String {
        switch step {
        case .email: return busy ? "발송 중..." : "인증 메일 받기"
        case .code: return busy ? "확인 중..." : "인증번호 확인"
        case .password: return busy ? "변경 중..." : "비밀번호 변경"
        case .done: return "로그인하기"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            FinderNavBar(title: "", onBack: back).disabled(busy)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(resetFont(24, "Bold")).lineSpacing(6).padding(.top, 60)
                    Text(guide).font(resetFont(14, "Medium")).foregroundStyle(ResetColors.gray).lineSpacing(4).padding(.top, 15)
                    input.padding(.top, 42)
                    if let message {
                        Text(message).font(resetFont(12, "SemiBold")).foregroundStyle(ResetColors.error).lineSpacing(4).padding(.top, 10)
                    }
                    if shouldRestart {
                        Button("처음부터 다시 진행") { restart() }
                            .font(resetFont(13, "Bold")).foregroundStyle(ResetColors.green).padding(.top, 10)
                    }
                }.padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading).disabled(busy)
            }.scrollDismissesKeyboard(.interactively)
            Button(action: advance) {
                Text(buttonTitle).font(resetFont(16, "Bold")).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 56)
                    .background(canContinue ? ResetColors.green : ResetColors.line, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).disabled(!canContinue).padding(.horizontal, 20).padding(.vertical, 20)
        }.background(.white).foregroundStyle(.black).toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden().interactiveDismissDisabled(busy)
            .onDisappear { cooldown?.cancel() }
    }

    @ViewBuilder private var input: some View {
        switch step {
        case .email:
            HStack(alignment: .center, spacing: 8) {
                VStack(spacing: 0) {
                    TextField("", text: $emailPrefix, prompt: Text("아이디").foregroundStyle(ResetColors.line).font(resetFont(16, "SemiBold")))
                        .font(resetFont(18, "Bold")).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.asciiCapable).textContentType(.username).focused($focused, equals: .email)
                        .submitLabel(.send).onSubmit(advance)
                        .padding(.horizontal, 16).frame(height: 56)
                    underline(.email, error: fieldErrors["email"])
                }
                Text(PasswordResetRules.domain).font(resetFont(12, "Medium")).foregroundStyle(Color(white: 85 / 255)).fixedSize()
            }.onChange(of: emailPrefix) { _, value in
                emailPrefix = String(value.trimmed.prefix(while: { $0 != "@" })); clearErrors()
            }
            fieldError(fieldErrors["email"])
        case .code:
            VStack(spacing: 0) {
                TextField("", text: $code, prompt: Text("6자리 숫자").foregroundStyle(ResetColors.line))
                    .font(resetFont(24, "Bold")).keyboardType(.numberPad).textContentType(.oneTimeCode).tracking(8)
                    .focused($focused, equals: .code)
                    .onChange(of: code) { _, value in code = String(value.filter(\.isNumber).prefix(6)); clearErrors() }
                    .padding(.horizontal, 16).frame(height: 56)
                underline(.code, error: fieldErrors["authCode"])
            }
            fieldError(fieldErrors["authCode"])
            Button(resendRemaining > 0 ? "재전송 (\(resendRemaining)초)" : "인증번호 재전송") { Task { await requestCode(advancing: false) } }
                .font(resetFont(13, "Bold")).foregroundStyle(resendRemaining > 0 ? ResetColors.gray : ResetColors.green)
                .disabled(resendRemaining > 0 || busy).padding(.top, 14)
        case .password:
            passwordField("새 비밀번호", text: $password, field: .password, error: fieldErrors["newPassword"])
            fieldError(fieldErrors["newPassword"])
            passwordField("새 비밀번호 확인", text: $passwordConfirm, field: .confirm, error: fieldErrors["newPasswordConfirm"]).padding(.top, 12)
            fieldError(fieldErrors["newPasswordConfirm"])
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(ResetColors.green)
                .frame(maxWidth: .infinity).accessibilityLabel("변경 완료")
        }
    }

    private func passwordField(_ label: String, text: Binding<String>, field: Field, error: String?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Group {
                    if passwordVisible {
                        TextField("", text: text, prompt: Text(label).foregroundStyle(ResetColors.line))
                    } else {
                        SecureField("", text: text, prompt: Text(label).foregroundStyle(ResetColors.line))
                    }
                }.font(resetFont(20, "SemiBold")).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .textContentType(.newPassword).focused($focused, equals: field)
                    .onChange(of: text.wrappedValue) { _, _ in clearErrors() }
                Button { passwordVisible.toggle() } label: {
                    Image(systemName: passwordVisible ? "eye.slash" : "eye").font(.system(size: 22)).foregroundStyle(ResetColors.gray)
                        .frame(width: 44, height: 44)
                }.accessibilityLabel(passwordVisible ? "비밀번호 숨기기" : "비밀번호 보기")
            }.padding(.horizontal, 16).frame(height: 56)
            underline(field, error: error)
        }
    }

    private func underline(_ field: Field, error: String?) -> some View {
        Rectangle().fill(error != nil ? ResetColors.error : focused == field ? ResetColors.green : ResetColors.line)
            .frame(height: focused == field ? 2 : 1)
    }

    @ViewBuilder private func fieldError(_ text: String?) -> some View {
        if let text, !text.isEmpty {
            Text(text).font(resetFont(12, "SemiBold")).foregroundStyle(ResetColors.error).padding(.top, 8)
        }
    }

    private func clearErrors() {
        if message != nil || !fieldErrors.isEmpty || shouldRestart { message = nil; fieldErrors = [:]; shouldRestart = false }
    }

    private func back() {
        switch step {
        case .email, .done: dismiss()
        case .code: code = ""; resetToken = nil; step = .email; clearErrors()
        case .password: password = ""; passwordConfirm = ""; step = .code; clearErrors()
        }
        focused = nil
    }

    private func restart() {
        cooldown?.cancel(); resendRemaining = 0
        emailPrefix = ""; code = ""; password = ""; passwordConfirm = ""; resetToken = nil
        step = .email; clearErrors()
    }

    private func advance() {
        guard canContinue else { return }
        focused = nil
        switch step {
        case .email: Task { await requestCode(advancing: true) }
        case .code: Task { await verifyCode() }
        case .password: Task { await confirmPassword() }
        case .done: dismiss()
        }
    }

    @MainActor private func requestCode(advancing: Bool) async {
        guard PasswordResetRules.isValidEmail(emailPrefix), !busy else { message = "학교 이메일을 입력해주세요."; return }
        busy = true; clearErrors(); defer { busy = false }
        do {
            try await session.client.requestPasswordReset(email: email)
            code = ""; resetToken = nil
            startCooldown(PasswordResetRules.resendCooldownSeconds)
            if advancing { step = .code }
        } catch is CancellationError {} catch { handle(error, fallback: "인증번호 발송에 실패했습니다.", confirming: false) }
    }

    @MainActor private func verifyCode() async {
        guard PasswordResetRules.isValidCode(code), !busy else { message = "인증번호 6자리를 입력해주세요."; return }
        busy = true; clearErrors(); defer { busy = false }
        do {
            resetToken = try await session.client.verifyPasswordReset(email: email, authCode: code)
            code = ""; step = .password
        } catch is CancellationError {}
        catch APIError.invalidResponse {
            message = "인증 정보를 확인할 수 없습니다. 새 인증번호를 요청해주세요."; shouldRestart = true
        } catch { handle(error, fallback: "인증번호를 확인해주세요.", confirming: false) }
    }

    @MainActor private func confirmPassword() async {
        guard !busy else { return }
        var errors: [String: String] = [:]
        if !PasswordResetRules.isValidPassword(password) { errors["newPassword"] = PasswordResetRules.passwordRule }
        if password != passwordConfirm { errors["newPasswordConfirm"] = PasswordResetRules.mismatch }
        guard errors.isEmpty else { fieldErrors = errors; return }
        guard let token = resetToken else {
            message = "인증 시간이 만료되었습니다. 처음부터 다시 진행해주세요."; shouldRestart = true; return
        }
        busy = true; clearErrors(); defer { busy = false }
        do {
            try await session.client.confirmPasswordReset(resetToken: token, newPassword: password, newPasswordConfirm: passwordConfirm)
            password = ""; passwordConfirm = ""; resetToken = nil
            step = .done
        } catch is CancellationError {} catch { handle(error, fallback: "비밀번호 변경에 실패했습니다.", confirming: true) }
    }

    /// Android PasswordResetViewModel.error(): field map, Retry-After cool-down, and restart hints for
    /// a confirm step whose token may already be consumed (400/500/503).
    private func handle(_ error: Error, fallback: String, confirming: Bool) {
        guard let apiError = error as? APIError else { message = "서버와 연결할 수 없습니다. 잠시 후 다시 시도해주세요."; return }
        switch apiError {
        case .rateLimited(let text, let retryAfter):
            startCooldown(retryAfter)
            message = text.isEmpty ? "요청이 너무 많습니다. 잠시 후 다시 시도해주세요." : text
        case .invalidFields(_, let fields, let status):
            fieldErrors = fields
            shouldRestart = confirming && status == 400
        case .server(let text, let status):
            switch status {
            case 503: message = confirming ? "일시적인 장애입니다. 새 인증 절차를 진행해주세요." : "일시적인 장애입니다. 잠시 후 다시 시도해주세요."
            case 500: message = confirming ? "변경 결과를 확인할 수 없습니다. 새 인증 절차를 진행해주세요." : "오류가 발생했습니다. 잠시 후 다시 시도해주세요."
            default: message = text.isEmpty ? fallback : text
            }
            shouldRestart = confirming && [400, 500, 503].contains(status)
        case .connection(let text): message = text
        default: message = fallback
        }
    }

    private func startCooldown(_ seconds: Int) {
        cooldown?.cancel()
        resendRemaining = max(0, seconds)
        cooldown = Task { @MainActor in
            while resendRemaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { resendRemaining -= 1 }
            }
        }
    }
}
