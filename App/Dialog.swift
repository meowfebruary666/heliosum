import SwiftUI

/// A question or message. Liquid Glass uses the system's alert, the other themes draw their own.
struct Dialog {
    var title: String
    var message = ""
    /// Text to start with, when the dialog asks for text.
    var field: String?
    var confirm = "OK"
    var cancel: String?
    var destructive = false

    /// The screen on top, so that dialogs also appear over sheets.
    @MainActor static var front: UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        var top = windows.first?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// Answers with the entered text, or nil when canceled. Always answers exactly once.
    @MainActor func show(from host: UIViewController, answer: @escaping (String?) -> Void) {
        let theme = Theme.current
        guard theme.kind == .glass else {
            let screen = DialogHost(self, theme: theme, answer: answer)
            // Incognito is dark whatever the system uses.
            screen.overrideUserInterfaceStyle = host.traitCollection.userInterfaceStyle
            host.present(screen, animated: true)
            return
        }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if let field { alert.addTextField { $0.text = field } }
        if let cancel { alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in answer(nil) }) }
        alert.addAction(UIAlertAction(title: confirm, style: destructive ? .destructive : .default) { [weak alert] _ in
            answer(alert?.textFields?.first?.text ?? "")
        })
        host.present(alert, animated: true)
    }

    /// Shows the dialog as soon as the screen is ready, for example after a sheet has closed.
    @MainActor func show(answer: @escaping (String?) -> Void = { _ in }) {
        Task {
            for _ in 0..<50 {
                if let front = Self.front, front.viewIfLoaded?.window != nil, front.transitionCoordinator == nil,
                   !front.isBeingPresented {
                    show(from: front, answer: answer)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            answer(nil)
        }
    }
}

private final class DialogHost: UIHostingController<AnyView> {
    private var answer: ((String?) -> Void)?

    init(_ dialog: Dialog, theme: Theme, answer: @escaping (String?) -> Void) {
        self.answer = answer
        super.init(rootView: AnyView(EmptyView()))
        rootView = AnyView(DialogView(dialog: dialog) { [weak self] in self?.finish($0) }.environment(\.theme, theme))
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        view.backgroundColor = .clear
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func finish(_ text: String?) {
        let reply = answer
        answer = nil
        guard let reply else { return }
        dismiss(animated: true) { reply(text) }
    }

    /// Something else may close the dialog. The question still needs an answer.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        answer?(nil)
        answer = nil
    }
}

private struct DialogView: View {
    let dialog: Dialog
    let finish: (String?) -> Void
    @State private var text: String
    @Environment(\.theme) private var theme

    init(dialog: Dialog, finish: @escaping (String?) -> Void) {
        self.dialog = dialog
        self.finish = finish
        _text = State(initialValue: dialog.field ?? "")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.kind == .helium ? 12 : 28)
        ZStack {
            Color.black.opacity(theme.kind == .nothing ? 0.6 : 0.36).ignoresSafeArea().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 16) {
                Text(dialog.title).font(title).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
                if !dialog.message.isEmpty {
                    // Websites and extensions can send very long texts.
                    if dialog.message.count > 400 || dialog.message.filter({ $0 == "\n" }).count > 10 {
                        ScrollView { message }.frame(height: 280)
                    } else {
                        message.fixedSize(horizontal: false, vertical: true)
                    }
                }
                if dialog.field != nil {
                    TextField("", text: $text).font(theme.font(.body)).foregroundStyle(theme.text).tint(theme.accent)
                        .submitLabel(.done).onSubmit { finish(text) }.accessibilityLabel(dialog.title)
                        .padding(.horizontal, 14).frame(height: 48)
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.kind == .nothing ? 24 : theme.kind == .material ? 4 : 8)
                                .strokeBorder(theme.secondary, lineWidth: 1)
                        }
                }
                HStack(spacing: 8) {
                    if theme.kind != .nothing { Spacer(minLength: 0) }
                    if let cancel = dialog.cancel {
                        Button(cancel) { finish(nil) }.buttonStyle(ActionStyle(prominent: false, wide: theme.kind == .nothing))
                    }
                    // Material's dialogs have text buttons only.
                    Button(dialog.confirm) { finish(text) }
                        .buttonStyle(ActionStyle(prominent: theme.kind != .material, destructive: dialog.destructive,
                                                 wide: theme.kind == .nothing))
                }.padding(.top, 4)
            }
            .padding(24).frame(maxWidth: 340).background(theme.panel, in: shape)
            .overlay { if theme.kind != .material { shape.strokeBorder(theme.outline, lineWidth: 1) } }
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
            .padding(28).modifier(Arrive(from: 0.7))
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { finish(nil) }
    }

    private var message: some View {
        Text(dialog.message).font(theme.font(.subheadline)).foregroundStyle(theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: Font {
        switch theme.kind {
        case .material: .custom("GoogleSansFlex-Regular", size: 24, relativeTo: .title2)
        case .nothing: theme.font(.title3, .semibold)
        case .helium, .glass: theme.font(.headline, .semibold)
        }
    }
}
