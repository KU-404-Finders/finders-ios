import SwiftUI
import Combine

// Layout and copy mirror the Android login, signup, and profile screens.
private enum WithdrawalCopy {
    static let confirmation = "계정과 작성한 게시글·댓글이 삭제됩니다.\n채팅·신고 기록은 탈퇴한 사용자로 남으며,\n같은 이메일로 다시 가입할 수 있습니다."
}

private enum AccountColors {
    static let loginGreen = Color(red: 74 / 255, green: 103 / 255, blue: 65 / 255)
    static let green = Color(red: 27 / 255, green: 100 / 255, blue: 37 / 255)
    static let canvas = Color(white: 244 / 255)
    static let line = Color(white: 217 / 255)
    static let gray = Color(white: 145 / 255)
    static let error = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
}

private func accountFont(_ size: CGFloat, _ weight: String = "Regular") -> Font {
    .custom("Pretendard-" + weight, size: size)
}

@MainActor
private final class AccountTransitions: ObservableObject {
    static let shared = AccountTransitions()
    @Published var didWithdraw = false
}

struct WelcomeView: View {
    @EnvironmentObject private var session: AppSession
    @StateObject private var transitions = AccountTransitions.shared
    @State private var emailPrefix = ""
    @State private var password = ""
    @State private var passwordVisible = false
    @State private var busy = false
    @State private var error: String?
    @State private var showsSignup = false
    @State private var showsPasswordReset = false
    @State private var loginDialog: LoginDialog?
    @State private var withdrawing = false
    private enum LoginDialog { case suspended, confirmWithdrawal }
    @FocusState private var focused: Field?
    private enum Field { case email, password }
    private var canLogin: Bool { !emailPrefix.trimmed.isEmpty && !password.trimmed.isEmpty && !busy }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // Text-only wordmark since 2026-11-23: the university mascot is no longer used
                    // anywhere in the app. The block keeps the form below the top third of the screen.
                    Spacer().frame(height: 110)
                    Image("img_finders_wordmark").resizable().scaledToFit()
                        .frame(width: 230).accessibilityLabel("찾을건대 로고")
                    Spacer().frame(height: 84)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("학교 이메일").font(accountFont(12, "Bold")).foregroundStyle(Color(white: 85 / 255))
                        HStack(spacing: 12) {
                            Image(systemName: "envelope").font(.system(size: 20)).foregroundStyle(.gray).frame(width: 24)
                            TextField("", text: $emailPrefix, prompt: Text("아이디").foregroundStyle(Color(white: 0.75)))
                                .font(accountFont(14)).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .keyboardType(.asciiCapable).textContentType(.username).focused($focused, equals: .email)
                                .submitLabel(.next).onSubmit { focused = .password }
                            Text("@konkuk.ac.kr").font(accountFont(14)).foregroundStyle(Color(white: 0.75)).fixedSize()
                        }.padding(.horizontal, 14).frame(height: 56)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(borderColor(.email), lineWidth: focused == .email ? 2 : 1))
                    }
                    Spacer().frame(height: 20)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("비밀번호").font(accountFont(12, "Bold")).foregroundStyle(Color(white: 85 / 255))
                        HStack(spacing: 12) {
                            Image(systemName: "lock").font(.system(size: 20)).foregroundStyle(.gray).frame(width: 24)
                            Group {
                                if passwordVisible {
                                    TextField("", text: $password, prompt: Text("비밀번호를 입력하세요").foregroundStyle(Color(white: 0.75)))
                                } else {
                                    SecureField("", text: $password, prompt: Text("비밀번호를 입력하세요").foregroundStyle(Color(white: 0.75)))
                                }
                            }.font(accountFont(14)).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .textContentType(.password).focused($focused, equals: .password).submitLabel(.go).onSubmit(login)
                            Button { passwordVisible.toggle() } label: {
                                Image(systemName: passwordVisible ? "eye.slash" : "eye")
                                    .font(.system(size: 20)).foregroundStyle(.gray).frame(width: 30, height: 44)
                            }.accessibilityLabel(passwordVisible ? "비밀번호 숨기기" : "비밀번호 보기")
                        }.padding(.horizontal, 14).frame(height: 56)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(borderColor(.password), lineWidth: focused == .password ? 2 : 1))
                    }
                    Spacer().frame(height: 8)
                    if let message = error ?? session.errorMessage {
                        Text(message).font(accountFont(12)).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                    } else { Spacer().frame(height: 16) }
                    Spacer().frame(height: 24)
                    Button(action: login) {
                        Text(withdrawing ? "탈퇴 처리 중..." : (busy ? "로그인 중..." : "로그인 →")).font(accountFont(16, "Bold"))
                            .foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 52)
                            .background(canLogin ? AccountColors.loginGreen : AccountColors.line, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(!canLogin)
                    Spacer().frame(height: 20)
                    HStack(spacing: 10) {
                        Text("아직 회원이 아니신가요?").font(accountFont(12)).foregroundStyle(.gray)
                        Button("회원가입") { showsSignup = true }
                            .font(accountFont(12, "Bold")).foregroundStyle(AccountColors.loginGreen)
                    }
                    Spacer().frame(height: 16)
                    // Android LoginScreen: "비밀번호를 잊으셨나요?" opens the email-code-password reset flow.
                    Button("비밀번호를 잊으셨나요?") { showsPasswordReset = true }
                        .font(accountFont(12, "Bold")).foregroundStyle(AccountColors.loginGreen)
                        .frame(minHeight: 32)
                }.padding(.horizontal, 24).padding(.bottom, 20).disabled(busy)
            }.background(.white).foregroundStyle(.black).scrollDismissesKeyboard(.interactively)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $showsSignup) { AndroidSignupView() }
                .navigationDestination(isPresented: $showsPasswordReset) { PasswordResetView() }
                .onChange(of: emailPrefix) { _, value in
                    if value.contains("@") { emailPrefix = String(value.prefix(while: { $0 != "@" })) }
                    error = nil; session.errorMessage = nil
                }
                .onChange(of: password) { _, _ in error = nil; session.errorMessage = nil }
                .fullScreenCover(isPresented: $transitions.didWithdraw) {
                    AccountDialog(title: "탈퇴가 완료되었습니다.", message: "확인을 누르면 로그인 화면으로 이동합니다.",
                                  actionTitle: "확인", actionColor: AccountColors.green, onCancel: nil) {
                        password = ""
                        transitions.didWithdraw = false
                    }.presentationBackground(.clear)
                }
        }
        .overlay {
            if let kind = loginDialog {
                AccountDialog(
                    title: kind == .suspended ? "이용이 정지된 계정입니다." : "정말 탈퇴하시겠습니까?",
                    message: kind == .suspended ? "회원 탈퇴를 원하시면 아래 버튼을 눌러주세요." : WithdrawalCopy.confirmation,
                    actionTitle: kind == .suspended ? "회원 탈퇴" : "탈퇴하기",
                    actionColor: kind == .suspended ? AccountColors.green : Color(red: 195 / 255, green: 85 / 255, blue: 85 / 255),
                    onCancel: { loginDialog = nil; session.cancelWithdrawal() }
                ) {
                    if kind == .suspended { loginDialog = .confirmWithdrawal }
                    else { withdrawSuspendedAccount() }
                }
            }
        }
        .onDisappear { loginDialog = nil; session.cancelWithdrawal() }
    }

    private func withdrawSuspendedAccount() {
        guard !busy else { return }
        loginDialog = nil; focused = nil; busy = true; withdrawing = true; error = nil
        Task { @MainActor in
            defer { busy = false; withdrawing = false }
            do {
                try await session.withdraw()
                password = ""
                transitions.didWithdraw = true
            } catch is CancellationError {} catch {
                self.error = error.localizedDescription + " 다시 로그인한 후 탈퇴를 진행해주세요."
            }
        }
    }

    private func borderColor(_ field: Field) -> Color {
        if error != nil || session.errorMessage != nil { return .red }
        return focused == field ? AccountColors.loginGreen : AccountColors.line
    }

    private func login() {
        guard canLogin else { return }
        focused = nil; busy = true; error = nil
        let email = emailPrefix.trimmed + "@konkuk.ac.kr"
        let submittedPassword = password
        Task { @MainActor in
            defer { busy = false }
            do { try await session.login(email: email, password: submittedPassword) }
            catch APIError.suspendedAccount { password = ""; loginDialog = .suspended }
            catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

private struct AndroidSignupView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var name = ""
    @State private var password = ""
    @State private var passwordVisible = false
    @State private var emailPrefix = ""
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?
    // App Review 1.2: users agree to the terms (no tolerance for objectionable content or abuse)
    // and the privacy policy before an account is created. Both are required, on a screen of their
    // own before the name is asked.
    @State private var agreedTerms = false
    @State private var agreedPrivacy = false
    @State private var consentDone = false
    @FocusState private var fieldFocused: Bool

    private var email: String { emailPrefix.trimmed + "@konkuk.ac.kr" }
    private var validName: Bool { name.range(of: "^[가-힣]{2,5}$", options: .regularExpression) != nil }
    private var validPassword: Bool { password.count >= 6 && password.contains(where: \.isLetter) && password.contains(where: \.isNumber) }
    private var inputError: String? {
        if step == 0 && !name.isEmpty && !validName { return "이름은 한글 2~5자여야 합니다." }
        if step == 1 && !password.isEmpty && !validPassword { return "비밀번호는 6자 이상이며, 영문과 숫자를 모두 포함해야 합니다." }
        return error
    }
    private var enabled: Bool {
        guard !busy else { return false }
        switch step {
        case 0: return validName
        case 1: return validPassword
        case 2: return !emailPrefix.trimmed.isEmpty
        case 3: return code.count == 6 && code.allSatisfy(\.isNumber)
        default: return true
        }
    }
    private var title: String {
        switch step {
        case 0: return "이름을 알려주세요"
        case 1: return "사용할 비밀번호를\n입력해주세요"
        case 2: return "학교 이메일을\n입력해주세요"
        default: return "메일로 보내드린\n인증번호를 입력해주세요"
        }
    }
    private var buttonTitle: String {
        switch step {
        case 0, 1: return "다음"
        case 2: return busy ? "발송 중..." : "인증 메일 받기"
        case 3: return busy ? "처리 중..." : "인증하기"
        default: return "로그인하기"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !consentDone {
                consentScreen
            } else if step < 4 {
                AccountBackBar {
                    error = nil; fieldFocused = false
                    if step == 0 { consentDone = false } else { step -= 1 }
                }.disabled(busy)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(accountFont(24, "Bold")).lineSpacing(6).padding(.top, 60)
                        if step == 0 {
                            Text("서비스 내 닉네임으로 실명이 사용돼요.").font(accountFont(14, "Medium"))
                                .foregroundStyle(AccountColors.gray).padding(.top, 15)
                        } else if step == 2 {
                            Text("건국인 인증을 위해 필요해요.").font(accountFont(14, "Medium"))
                                .foregroundStyle(AccountColors.gray).padding(.top, 15)
                        } else if step == 3 {
                            Text("\(email) 로 보냈어요.").font(accountFont(14, "Medium"))
                                .foregroundStyle(AccountColors.gray).padding(.top, 15)
                        }
                        signupInput.padding(.top, 50)
                        if let inputError {
                            Text(inputError).font(accountFont(12, "SemiBold")).foregroundStyle(AccountColors.error).padding(.top, 8)
                        }
                    }.padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading).disabled(busy)
                }.scrollDismissesKeyboard(.interactively)
                accountBottomButton(buttonTitle, enabled: enabled, action: advance)
                    .padding(.horizontal, 20).padding(.vertical, 20)
            } else {
                Spacer().frame(height: 200)
                Image("img_complete_signup_mark").resizable().scaledToFit().frame(width: 130, height: 130)
                    .accessibilityLabel("회원가입완료")
                Spacer().frame(height: 35)
                Text("가입이 성공적으로\n완료되었습니다").font(accountFont(24, "SemiBold")).multilineTextAlignment(.center)
                Spacer(minLength: 24)
                accountBottomButton("로그인하기", enabled: true) { dismiss() }.padding(.horizontal, 20)
                Spacer().frame(height: 54)
            }
        }.background(.white).foregroundStyle(.black).toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden().interactiveDismissDisabled(busy)
    }

    @ViewBuilder private var signupInput: some View {
        if step == 2 {
            HStack(alignment: .center, spacing: 8) {
                VStack(spacing: 0) {
                    TextField("", text: $emailPrefix, prompt: Text("아이디").foregroundStyle(AccountColors.line).font(accountFont(16, "SemiBold")))
                        .font(accountFont(18, "Bold")).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.asciiCapable).textContentType(.emailAddress).focused($fieldFocused)
                        .padding(.horizontal, 16).frame(height: 56)
                    inputUnderline
                }
                Text("@konkuk.ac.kr").font(accountFont(12, "Medium")).foregroundStyle(Color(white: 85 / 255)).fixedSize()
            }.onChange(of: emailPrefix) { _, value in
                emailPrefix = String(value.trimmed.prefix(while: { $0 != "@" })); error = nil
            }
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Group {
                        if step == 0 {
                            TextField("", text: $name, prompt: Text("예 ) 김건국").foregroundStyle(AccountColors.line))
                                .textContentType(.name)
                        } else if step == 1 {
                            Group {
                                if passwordVisible {
                                    TextField("", text: $password, prompt: Text("비밀번호").foregroundStyle(AccountColors.line))
                                } else {
                                    SecureField("", text: $password, prompt: Text("비밀번호").foregroundStyle(AccountColors.line))
                                }
                            }.textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.newPassword)
                        } else {
                            TextField("", text: $code, prompt: Text("6자리 숫자").foregroundStyle(AccountColors.line))
                                .keyboardType(.numberPad).textContentType(.oneTimeCode).tracking(8)
                                .onChange(of: code) { _, value in code = String(value.filter(\.isNumber).prefix(6)); error = nil }
                        }
                    }.font(accountFont(24, step == 3 ? "Bold" : "SemiBold")).focused($fieldFocused)
                    if step == 1 {
                        Button { passwordVisible.toggle() } label: {
                            Image(systemName: passwordVisible ? "eye.slash" : "eye").font(.system(size: 22)).foregroundStyle(AccountColors.gray)
                                .frame(width: 40, height: 44)
                        }.accessibilityLabel(passwordVisible ? "비밀번호 숨기기" : "비밀번호 보기")
                    }
                }.padding(.horizontal, 16).frame(height: 56)
                inputUnderline
            }
        }
    }

    private var inputUnderline: some View {
        Rectangle().fill(inputError != nil ? AccountColors.error : fieldFocused ? AccountColors.loginGreen : AccountColors.line)
            .frame(height: fieldFocused ? 2 : 1)
    }

    /// First screen of the signup: both agreements, then "동의하고 계속하기" opens the name step.
    @ViewBuilder private var consentScreen: some View {
        AccountBackBar { dismiss() }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("약관에 동의해주세요").font(accountFont(24, "Bold")).lineSpacing(6).padding(.top, 60)
                Text("찾을건대를 이용하려면 아래 내용에 동의해야 해요.").font(accountFont(14, "Medium"))
                    .foregroundStyle(AccountColors.gray).padding(.top, 15)
                consent.padding(.top, 40)
            }.padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
        }
        accountBottomButton("동의하고 계속하기", enabled: agreedTerms && agreedPrivacy) { consentDone = true }
            .padding(.horizontal, 20).padding(.vertical, 20)
    }

    private var consent: some View {
        let all = Binding(get: { agreedTerms && agreedPrivacy }, set: { agreedTerms = $0; agreedPrivacy = $0 })
        return VStack(alignment: .leading, spacing: 4) {
            consentRow("전체 동의", isOn: all, document: nil, weight: "Bold", size: 16)
            Rectangle().fill(AccountColors.line).frame(height: 1).padding(.vertical, 8)
            consentRow("[필수] 이용약관에 동의합니다", isOn: $agreedTerms, document: SupportLinks.terms)
            consentRow("[필수] 개인정보 처리방침에 동의합니다", isOn: $agreedPrivacy, document: SupportLinks.privacyPolicy)
            Text("부적절한 게시글이나 다른 이용자를 괴롭히는 행위는 허용되지 않으며, 신고되면 게시글 삭제와 이용 제한이 이루어질 수 있습니다.")
                .font(accountFont(12)).foregroundStyle(AccountColors.gray).lineSpacing(3).padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// `document` nil shows no "보기" link.
    private func consentRow(_ text: String, isOn: Binding<Bool>, document: URL?, weight: String = "Medium", size: CGFloat = 14) -> some View {
        HStack(spacing: 8) {
            Button { isOn.wrappedValue.toggle() } label: {
                HStack(spacing: 10) {
                    Image(systemName: isOn.wrappedValue ? "checkmark.square.fill" : "square").font(.system(size: 22))
                        .foregroundStyle(isOn.wrappedValue ? AccountColors.loginGreen : AccountColors.line)
                    Text(text).font(accountFont(size, weight)).foregroundStyle(.black)
                }.frame(minHeight: 40).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
            Spacer(minLength: 4)
            if let document {
                Link(destination: document) {
                    Text("보기").font(accountFont(13, "Medium")).underline().foregroundStyle(AccountColors.gray)
                        .frame(minWidth: 44, minHeight: 40)
                }.accessibilityLabel(text.replacingOccurrences(of: "에 동의합니다", with: " 보기"))
            }
        }
    }

    private func advance() {
        guard enabled else { return }
        fieldFocused = false; error = nil
        if step < 2 { step += 1; return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                if step == 2 { try await session.client.sendVerification(email: email); step = 3 }
                else { try await session.client.signup(email: email, authCode: code, password: password, name: name); step = 4 }
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

struct ProfileView: View {
    var onHome: () -> Void = {}
    var onSearch: () -> Void = {}
    @EnvironmentObject private var session: AppSession
    @AppStorage("showMatchScores") private var showMatchScores = false
    @ObservedObject private var leaveReminder = LeaveReminderMonitor.shared
    @State private var dialog: ProfileDialog?
    @State private var myPosts: ItemType?
    @State private var busy = false
    @State private var loading = false
    @State private var error: String?
    private enum ProfileDialog: String, Identifiable { case logout, withdraw; var id: String { rawValue } }

    // Top: who is signed in and their posts. Below: everything else as an iOS Settings-style list
    // (inset groups, tile icons, footers), so new entries do not turn the page into a stack of cards.
    var body: some View {
        VStack(spacing: 0) {
            // Same bar as the boards, except that the left button goes back to the found board.
            ZStack {
                FinderTopBarTitle(title: "마이페이지")
                HStack(spacing: 0) {
                    FinderIconButton(systemName: "house", label: "습득물 게시판으로 이동", size: 21, weight: .medium,
                                     tint: .white, action: onHome)
                    Spacer(minLength: 0)
                    InboxBellLink()
                    FinderIconButton(systemName: "magnifyingglass", label: "검색", size: 20, weight: .semibold,
                                     tint: .white, action: onSearch)
                }
            }.padding(.horizontal, 12).frame(height: 56).background(AccountColors.green)
            List {
                Section { profileRow }
                Section {
                    HStack(spacing: 12) {
                        Button { myPosts = .lost } label: {
                            writtenPostCard(title: "물건 찾기", count: session.user?.lostItemCount, type: .lost)
                        }.buttonStyle(.plain)
                        Button { myPosts = .found } label: {
                            writtenPostCard(title: "습득 신고", count: session.user?.foundItemCount, type: .found)
                        }.buttonStyle(.plain)
                    }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                } header: { sectionHeader("내가 작성한 게시물") }
                if let error {
                    Section { Text(error).font(accountFont(14)).foregroundStyle(AccountColors.error) }
                }
                // Server PR #61: per-user notification settings. The inbox itself opens from the bell
                // in the top bar (InboxBellLink).
                Section {
                    NavigationLink { NotificationSettingsView() } label: {
                        SettingsRow(icon: "bell.badge.fill", color: Color(hex: 0xFF3B30), title: "알림 설정")
                    }
                    // Device-only reminder when leaving a chosen building (LeaveReminderMonitor).
                    NavigationLink { LeaveReminderSettingsView() } label: {
                        SettingsRow(icon: "figure.walk", color: Color(hex: 0xFF9500), title: "분실물 예방 알림",
                                    value: leaveReminder.settings.enabled ? "켬" : "끔")
                    }
                } header: { sectionHeader("알림") }
                Section {
                    Toggle(isOn: $showMatchScores) {
                        SettingsRow(icon: "percent", color: Color(hex: 0x34C759), title: "유사도 표시 모드")
                    }
                } header: { sectionHeader("표시") } footer: {
                    sectionFooter("추천 글에 위치·텍스트·이미지·종합 점수를 표시합니다. 점수가 없는 항목은 —로 표시합니다.")
                }
                // Blocks made from a post's ⋮ menu are listed and lifted here (server PR #52:
                // GET /users/me/blocks, DELETE /users/{id}/block). Android has the API but no screen yet.
                Section {
                    NavigationLink { BlockedUsersView() } label: {
                        SettingsRow(icon: "hand.raised.fill", color: Color(hex: 0x8E8E93), title: "차단한 사용자")
                    }
                } header: { sectionHeader("개인정보 보호") }
                // Android MainNavGraph: showAdminMenu = userViewModel.me?.role == "ADMIN". Server PR #59
                // sends role/admin in /users/me; the screens call /api/v1/admin/** (AdminViews.swift).
                if session.user?.isAdmin == true {
                    Section {
                        NavigationLink { AdminDashboardView() } label: {
                            SettingsRow(icon: "shield.lefthalf.filled", color: AccountColors.green, title: "관리자 페이지")
                        }
                    } header: { sectionHeader("관리") } footer: {
                        sectionFooter("신고, 사용자 및 게시글을 관리합니다.")
                    }
                }
                // App Review 5.1.1(i) asks for the privacy policy inside the app, 1.2 and 1.5 for a way
                // to reach the developer. Both open outside the app (browser, Mail).
                Section {
                    Link(destination: SupportLinks.privacyPolicy) {
                        SettingsRow(icon: "lock.doc.fill", color: Color(hex: 0x007AFF), title: "개인정보 처리방침")
                    }
                    if let terms = SupportLinks.terms {
                        Link(destination: terms) {
                            SettingsRow(icon: "doc.text.fill", color: Color(hex: 0x5856D6), title: "이용약관")
                        }
                    }
                    Link(destination: SupportLinks.contactMail) {
                        SettingsRow(icon: "envelope.fill", color: Color(hex: 0x34C759), title: "문의하기")
                    }
                } header: { sectionHeader("지원") }
                Section {
                    Button { dialog = .logout } label: {
                        Text("로그아웃").font(accountFont(16)).foregroundStyle(AccountColors.green).frame(maxWidth: .infinity)
                    }
                }
                Section {
                    Button { dialog = .withdraw } label: {
                        Text(busy ? "처리 중..." : "탈퇴하기").font(accountFont(16)).foregroundStyle(Color(hex: 0xFF3B30)).frame(maxWidth: .infinity)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 14) {
                        sectionFooter(WithdrawalCopy.confirmation)
                        // Published developer contact (App Review 1.2, 1.5), above the version line.
                        VStack(spacing: 4) {
                            Text("이메일: \(SupportLinks.contactAddress)")
                            Text(Self.versionLabel)
                        }.font(accountFont(12)).foregroundStyle(SettingsStyle.secondary).tint(SettingsStyle.secondary)
                            .frame(maxWidth: .infinity).padding(.bottom, 8)
                    }
                }
            }.listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 16, for: .scrollContent)
                .tint(AccountColors.green).disabled(busy).finderRefreshable { await refresh() }
        }.background(SettingsStyle.canvas).foregroundStyle(.black).toolbar(.hidden, for: .navigationBar)
            .task { await refresh() }
            .navigationDestination(item: $myPosts) { MyPostsView(type: $0) }
            .fullScreenCover(item: $dialog) { kind in
                AccountDialog(
                    title: kind == .logout ? "로그아웃 하시겠습니까?" : "정말 탈퇴하시겠습니까?",
                    message: kind == .logout ? "다시 이용하려면 로그인이 필요합니다." : WithdrawalCopy.confirmation,
                    actionTitle: kind == .logout ? "로그아웃" : "탈퇴하기",
                    actionColor: kind == .logout ? AccountColors.green : Color(red: 195 / 255, green: 85 / 255, blue: 85 / 255),
                    onCancel: { dialog = nil }
                ) {
                    dialog = nil
                    if kind == .logout { logout() } else { withdraw() }
                }.presentationBackground(.clear)
            }
    }

    private static var versionLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "찾을건대 \(version) (\(build))"
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text).font(accountFont(13)).foregroundStyle(SettingsStyle.secondary)
    }
    private func sectionFooter(_ text: String) -> some View {
        Text(text).font(accountFont(12)).foregroundStyle(SettingsStyle.secondary).lineSpacing(2)
    }

    /// Like the account row at the top of the Settings app: initial, name, e-mail.
    private var profileRow: some View {
        HStack(spacing: 14) {
            Text(String((session.user?.name ?? "").prefix(1))).font(accountFont(26, "Bold")).foregroundStyle(AccountColors.green)
                .frame(width: 60, height: 60).background(Color(red: 207 / 255, green: 246 / 255, blue: 214 / 255), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(session.user?.name ?? "").font(accountFont(21, "Bold")).lineLimit(1)
                Text(session.user?.email ?? "").font(accountFont(13)).foregroundStyle(SettingsStyle.secondary).lineLimit(1)
            }
        }.padding(.vertical, 6).accessibilityElement(children: .combine)
    }

    private func writtenPostCard(title: String, count: Int?, type: ItemType) -> some View {
        let tint = type == .lost ? Color(red: 179 / 255, green: 38 / 255, blue: 30 / 255) : Color(red: 53 / 255, green: 95 / 255, blue: 46 / 255)
        let countText = loading && count == nil ? "..." : "\(count ?? 0)"
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    Circle().stroke(tint, lineWidth: 2)
                    if type == .lost { Text("i").font(accountFont(17, "Bold")) }
                    else { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)) }
                }.foregroundStyle(tint).frame(width: 28, height: 28)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xC7C7CC))
            }
            Text(title).font(accountFont(13, "SemiBold")).foregroundStyle(SettingsStyle.secondary).lineLimit(1).padding(.top, 12)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(countText).font(accountFont(countText.count <= 3 ? 26 : 22, "Bold"))
                Text("건").font(accountFont(14, "Medium"))
            }.padding(.top, 2)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: SettingsStyle.groupRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: SettingsStyle.groupRadius, style: .continuous))
            .accessibilityElement(children: .combine).accessibilityLabel("\(title) \(countText)건")
    }

    @MainActor private func refresh() async {
        loading = true
        defer { loading = false }
        do { try await session.refreshProfile(); error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func logout() {
        busy = true
        Task { @MainActor in await session.logout(); busy = false }
    }
    private func withdraw() {
        guard !busy else { return }
        busy = true; error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await session.withdraw(); AccountTransitions.shared.didWithdraw = true }
            catch { self.error = error.localizedDescription }
        }
    }
}

/// 마이페이지 → 차단한 사용자: the caller's block list with a confirm-then-unblock action.
private struct BlockedUsersView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var blocks: [BlockReceipt] = []
    @State private var page = 0
    @State private var hasMore = false
    @State private var loading = true
    @State private var error: String?
    @State private var target: BlockReceipt?
    @State private var working = false
    private static let pageSize = 50   // server page size for /users/me/blocks

    private var names: BlockedUserNames? { session.user.map { BlockedUserNames(accountID: $0.id) } }
    private func name(_ block: BlockReceipt) -> String { names?.displayName(for: block.blockedUserId) ?? "사용자 #\(block.blockedUserId)" }

    var body: some View {
        VStack(spacing: 0) {
            AccountBackBar(title: "차단한 사용자") { dismiss() }
            if loading && blocks.isEmpty {
                accountStateText("불러오는 중입니다.", color: Color(white: 119 / 255))
            } else if let error, blocks.isEmpty {
                accountStateText(error, color: Color(red: 179 / 255, green: 38 / 255, blue: 30 / 255))
            } else if blocks.isEmpty {
                accountStateText("차단한 사용자가 없습니다.", color: Color(white: 119 / 255))
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        Text("차단을 해제하면 그 사용자의 게시글이 다시 보이고 서로 채팅할 수 있습니다.")
                            .font(accountFont(12)).foregroundStyle(Color(white: 136 / 255)).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let error { Text(error).font(accountFont(12)).foregroundStyle(AccountColors.error).frame(maxWidth: .infinity, alignment: .leading) }
                        ForEach(blocks) { block in row(block) }
                        if hasMore { Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } } }
                    }.padding(.horizontal, 20).padding(.vertical, 18)
                }.finderRefreshable { await load(reset: true) }
            }
        }.background(AccountColors.canvas).foregroundStyle(.black).toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden().task { await load(reset: true) }
            .fullScreenCover(item: $target) { block in
                AccountDialog(title: "차단을 해제하시겠습니까?",
                              message: "\(name(block)) 님의 게시글이 다시 보이고\n서로 채팅할 수 있게 됩니다.",
                              actionTitle: "차단 해제", actionColor: AccountColors.green,
                              onCancel: { target = nil }) {
                    target = nil
                    Task { await unblock(block) }
                }.presentationBackground(.clear)
            }
    }

    private func row(_ block: BlockReceipt) -> some View {
        HStack(spacing: 12) {
            FinderAvatar(systemName: "person.fill", diameter: 40, muted: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name(block)).font(accountFont(15, "Bold")).foregroundStyle(Color(white: 34 / 255)).lineLimit(1)
                Text("차단일 \(AdminDate.display(block.createdAt))").font(accountFont(11)).foregroundStyle(Color(white: 136 / 255))
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { target = block } label: {
                Text("차단 해제").font(accountFont(12, "Bold")).foregroundStyle(AccountColors.green)
                    .padding(.horizontal, 12).frame(height: 32)
                    .overlay(Capsule().stroke(AccountColors.green.opacity(0.6), lineWidth: 1))
            }.buttonStyle(.plain).disabled(working)
        }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || hasMore else { return }
        loading = true; defer { loading = false }
        let nextPage = reset ? 0 : page + 1
        do {
            let result = try await session.client.blockedUsers(page: nextPage)
            if reset { blocks = result } else {
                let existing = Set(blocks.map(\.id))
                blocks.append(contentsOf: result.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasMore = result.count >= Self.pageSize; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    @MainActor private func unblock(_ block: BlockReceipt) async {
        guard !working else { return }
        working = true; defer { working = false }
        do {
            try await session.client.unblock(userID: block.blockedUserId)
            names?.forget(block.blockedUserId)
            blocks.removeAll { $0.id == block.id }; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

private struct MyPostsView: View {
    let type: ItemType
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var items: [FinderItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            AccountBackBar(title: type == .lost ? "나의 분실물 등록 내역" : "나의 습득물 등록 내역") { dismiss() }
            if loading {
                accountStateText("불러오는 중입니다.", color: Color(white: 119 / 255))
            } else if let error {
                accountStateText(error, color: Color(red: 179 / 255, green: 38 / 255, blue: 30 / 255))
            } else if items.isEmpty {
                accountStateText(type == .lost ? "등록한 분실물이 없습니다." : "등록한 습득물이 없습니다.", color: Color(white: 119 / 255))
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(items, id: \.stableID) { item in
                            NavigationLink { ItemDetailView(initialItem: item) } label: { postCard(item) }.buttonStyle(.plain)
                        }
                    }.padding(20)
                }.finderRefreshable { await load() }
            }
        }.background(AccountColors.canvas).foregroundStyle(.black).toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden().task { await load() }
    }

    private func postCard(_ item: FinderItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Color(white: 237 / 255)
                Text("IMG").font(accountFont(11, "Bold")).foregroundStyle(Color(white: 119 / 255))
                if let url = session.client.imageURL(item.imageUrl) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                }
            }.frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(item.kind).font(accountFont(11, "Bold")).foregroundStyle(AccountColors.green)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color(red: 228 / 255, green: 246 / 255, blue: 229 / 255), in: RoundedRectangle(cornerRadius: 5))
                    Text(item.isReturned ? "반환 완료" : "찾는 중").font(accountFont(12)).foregroundStyle(Color(white: 119 / 255))
                    Spacer(minLength: 0)
                    Text(String(item.createdAt.prefix(10))).font(accountFont(12)).foregroundStyle(Color(white: 119 / 255))
                }
                Text(item.title).font(accountFont(15, "Bold")).padding(.top, 10)
                if type == .found, let location = item.locationType {
                    Text(([location.rawValue] + (item.associatedBuildingNames.isEmpty ? [] : [item.associatedBuildingNames.joined(separator: ", ")])).joined(separator: " · "))
                        .font(accountFont(12)).foregroundStyle(Color(white: 119 / 255)).padding(.top, 8)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 16)).shadow(color: .black.opacity(0.06), radius: 1, y: 1)
    }

    @MainActor private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do { let result = try await session.client.myItems(type: type); try Task.checkCancellation(); items = result }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

private struct AccountBackBar: View {
    var title = ""
    let action: () -> Void
    var body: some View { FinderNavBar(title: title, onBack: action) }
}

private struct AccountDialog: View {
    let title: String
    let message: String
    let actionTitle: String
    let actionColor: Color
    let onCancel: (() -> Void)?
    let action: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea().onTapGesture { onCancel?() }
            VStack(spacing: 0) {
                Text(title).font(accountFont(20, "Bold")).foregroundStyle(Color(white: 34 / 255)).multilineTextAlignment(.center)
                Text(message).font(accountFont(15, "Medium")).foregroundStyle(Color(white: 154 / 255))
                    .lineSpacing(6).multilineTextAlignment(.center).padding(.top, 14)
                HStack(spacing: 12) {
                    if let onCancel {
                        Button(action: onCancel) {
                            Text("취소").font(accountFont(16, "Bold")).foregroundStyle(Color(white: 85 / 255))
                                .frame(maxWidth: .infinity).frame(height: 52)
                                .background(Color(white: 241 / 255), in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                    Button(action: action) {
                        Text(actionTitle).font(accountFont(16, "Bold")).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(actionColor, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }.padding(.top, 26)
            }.padding(.horizontal, 24).padding(.vertical, 26)
                .background(.white, in: RoundedRectangle(cornerRadius: 22)).padding(.horizontal, 24).frame(maxWidth: 440)
        }.interactiveDismissDisabled()
    }
}

private func accountBottomButton(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(accountFont(16, "Bold")).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 56)
            .background(enabled ? AccountColors.loginGreen : AccountColors.line, in: RoundedRectangle(cornerRadius: 8))
    }.buttonStyle(.plain).disabled(!enabled)
}

private func accountStateText(_ value: String, color: Color) -> some View {
    Text(value).font(accountFont(14)).foregroundStyle(color).frame(maxWidth: .infinity, maxHeight: .infinity)
}

/// Published developer contact and privacy policy (App Review 1.2, 1.5, 5.1.1(i)). The same policy
/// URL goes into App Store Connect.
enum SupportLinks {
    static let contactAddress = "yjwon20@konkuk.ac.kr"
    static let privacyPolicy = URL(string: "https://cypress-monkey-570.notion.site/41129506e322803fafc1eae07ce4925c")!
    static let contactMail = URL(string: "mailto:\(contactAddress)")!
    /// Terms of service page; nil would hide the "보기" link at signup and the 마이페이지 row.
    static let terms: URL? = URL(string: "https://cypress-monkey-570.notion.site/41f29506e32280d9ad75c85fc66dc6e7")
}
