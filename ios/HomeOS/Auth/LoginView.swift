import SwiftUI

/// "Log in" from the designs: username, a 4-digit code in four boxes, and a Log in button.
struct LoginView: View {
    @Environment(AppModel.self) private var app
    @Environment(NetworkMonitor.self) private var network

    @State private var username = ""
    @State private var code = ""
    @State private var error: LoginError?
    @State private var isSubmitting = false
    @FocusState private var focus: Field?

    private enum Field { case username, code }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                header
                VStack(alignment: .leading, spacing: 20) {
                    usernameField
                    codeField
                    if let error {
                        Label(error.message, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("login.error")
                    } else if !network.isOnline {
                        Label(LoginError.offline.message, systemImage: "wifi.slash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    loginButton
                }
                Text("Forgot your code? Ask whoever set up HomeOS.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.top, 72)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .onAppear { focus = .username }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "house")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            Text("HomeOS")
                .font(.largeTitle.bold())
            Text("Log in to your household")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var usernameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Username")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.leading, 4)
            TextField("Username", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .username)
                .onSubmit { focus = .code }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.fieldRadius).stroke(Theme.border))
                .accessibilityIdentifier("login.username")
        }
    }

    /// Four boxes over one hidden number-pad field, so the system keypad, paste and
    /// one-time-code autofill all work.
    private var codeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("4-digit code")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.leading, 4)
            ZStack {
                TextField("Code", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focus, equals: .code)
                    .opacity(0.02)
                    .accessibilityLabel("4-digit code")
                    .accessibilityValue("\(code.count) of 4 digits entered")
                    .accessibilityIdentifier("login.code")
                    .onChange(of: code) { _, new in
                        let digits = String(new.filter(\.isNumber).prefix(4))
                        if digits != new { code = digits }
                        // Clearing the code after a failure must keep the message.
                        if !digits.isEmpty { error = nil }
                        if digits.count == 4 { submit() }
                    }
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { index in
                        digitBox(index)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .onTapGesture { focus = .code }
        }
    }

    private func digitBox(_ index: Int) -> some View {
        let filled = index < code.count
        let active = focus == .code && index == min(code.count, 3)
        return Text(filled ? "•" : "")
            .font(.system(size: 28, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.fieldRadius)
                    .strokeBorder(filled || active ? Theme.accent : Theme.border,
                                  lineWidth: filled || active ? 2 : 1)
            )
    }

    private var loginButton: some View {
        Button(action: submit) {
            ZStack {
                Text("Log in").opacity(isSubmitting ? 0 : 1)
                if isSubmitting { ProgressView().tint(.white) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(!canSubmit)
        .padding(.top, 8)
        .accessibilityIdentifier("login.submit")
    }

    private var canSubmit: Bool {
        !isSubmitting && !username.trimmingCharacters(in: .whitespaces).isEmpty && code.count == 4
    }

    private func submit() {
        guard canSubmit else { return }
        guard network.isOnline else {
            error = .offline
            return
        }
        isSubmitting = true
        error = nil
        Task {
            defer { isSubmitting = false }
            do throws(LoginError) {
                try await app.login(username: username, code: code)
            } catch {
                self.error = error
                code = ""
                focus = .code
            }
        }
    }
}
