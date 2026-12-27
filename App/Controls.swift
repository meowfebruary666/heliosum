import SwiftUI

// Controls drawn for each theme. Liquid Glass uses the system's own, which already are Liquid Glass.
// Material sizes come from the tokens published with material-web.

extension Theme {
    /// Behind menus and dialogs.
    var panel: Color { kind == .material || kind == .nothing ? row : sheet }

    /// Big titles. Nothing sets them in dots.
    func title(_ size: CGFloat) -> Font {
        switch kind {
        case .nothing: .custom("Doto-Black", size: size + 4, relativeTo: .title)
        case .material: .custom("GoogleSansFlex-Regular", size: size, relativeTo: .title)
        case .helium, .glass: .system(.title3, weight: .semibold)
        }
    }
}

/// The line between rows: solid, or dots for Nothing.
struct Rule: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if theme.kind == .nothing {
                GeometryReader { area in
                    Path { path in
                        path.move(to: CGPoint(x: 1, y: 1))
                        path.addLine(to: CGPoint(x: area.size.width, y: 1))
                    }.stroke(theme.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.01, 6]))
                }.frame(height: 2)
            } else {
                theme.outline.frame(height: theme.kind == .material ? 1 : 0.5)
            }
        }.accessibilityHidden(true)
    }
}

// MARK: Sheets

struct SheetAction {
    let title: String
    let icon: String
    let run: () -> Void
}

/// A sheet with the theme's own header.
struct SheetScreen<Content: View>: View {
    let title: String
    var leading: SheetAction?
    let done: SheetAction
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if theme.kind == .glass {
                NavigationStack {
                    content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            if let leading {
                                ToolbarItem(placement: .cancellationAction) { Button(leading.title, action: leading.run) }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button(done.title, action: done.run).accessibilityIdentifier("sheet-done")
                            }
                        }
                }
            } else {
                VStack(spacing: 0) {
                    header
                    content
                }
                .background(theme.sheet.ignoresSafeArea())
                .presentationCornerRadius(theme.kind == .helium ? 16 : 28)
            }
        }
        .toggleStyle(ThemeToggle()).tint(theme.accent)
        .overlay { SparkLayer() }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(title).font(theme.title(28)).textCase(theme.kind == .nothing ? .uppercase : nil)
                    .foregroundStyle(theme.text).lineLimit(2).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                if let leading { button(leading, prominent: false) }
                button(done, prominent: true).accessibilityIdentifier("sheet-done")
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)
            if theme.kind != .material { Rule().padding(.horizontal, theme.kind == .nothing ? 20 : 0) }
        }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder private func button(_ action: SheetAction, prominent: Bool) -> some View {
        if theme.kind == .nothing {
            Button(action.title, systemImage: action.icon, action: action.run)
                .labelStyle(.iconOnly).buttonStyle(RoundStyle(prominent: prominent))
        } else {
            Button(action.title, action: action.run).buttonStyle(ActionStyle(prominent: prominent))
        }
    }
}

/// Nothing's round header buttons.
private struct RoundStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold))
            .foregroundStyle(prominent ? theme.sheet : theme.text).frame(width: 44, height: 44)
            .background(prominent ? theme.text : .clear, in: Circle())
            .overlay { Circle().strokeBorder(prominent ? .clear : theme.outline, lineWidth: 1) }
            .contentShape(Circle()).opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Filled and plain buttons with a text label.
struct ActionStyle: ButtonStyle {
    var prominent = true
    var destructive = false
    var wide = false
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        // Material's buttons change shape under the finger.
        let shape = RoundedRectangle(cornerRadius: theme.kind == .helium ? 8 : theme.kind == .material && configuration.isPressed ? 10 : 22)
        configuration.label.font(theme.label(.subheadline)).lineLimit(1).minimumScaleFactor(0.8)
            .textCase(theme.kind == .nothing ? .uppercase : nil)
            .foregroundStyle(foreground)
            .padding(.horizontal, theme.kind == .material && !prominent ? 12 : 18)
            .frame(maxWidth: wide ? .infinity : nil).frame(height: theme.kind == .helium ? 36 : 40)
            .background(background, in: shape)
            .overlay { if theme.kind == .nothing && !prominent { shape.strokeBorder(theme.outline, lineWidth: 1) } }
            .frame(minHeight: 44).contentShape(Rectangle())
            .opacity(configuration.isPressed ? (theme.kind == .material ? 0.8 : 0.55) : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }

    private var foreground: Color {
        if !prominent { return destructive ? theme.error : theme.kind == .nothing || theme.kind == .helium ? theme.text : theme.accent }
        if destructive { return theme.kind == .nothing || theme.kind == .glass ? .white : theme.sheet }
        return theme.kind == .nothing ? theme.sheet : theme.onAccent
    }

    private var background: Color {
        if !prominent { return theme.kind == .helium ? theme.field : .clear }
        if destructive { return theme.kind == .nothing ? theme.accent : theme.error }
        return theme.kind == .nothing ? theme.text : theme.accent
    }
}

// MARK: Settings lists

struct ThemedList<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.kind == .glass {
            Form { content }.modifier(SheetStyle())
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) { content }
                    .padding(.horizontal, 16).padding(.vertical, 20)
                    .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .font(theme.font(.body)).foregroundStyle(theme.text)
        }
    }
}

/// A titled group of rows: one card with lines, or Material's separate rounded rows.
struct ThemedSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.kind == .glass {
            Section {
                content
            } header: {
                if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.secondary) }
            } footer: {
                if let footer { Text(footer).font(.footnote).foregroundStyle(theme.secondary) }
            }.listRowBackground(theme.row)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if let title { heading(title) }
                Group(subviews: content) { rows in
                    VStack(spacing: theme.kind == .material ? 2 : 0) {
                        ForEach(rows) { row in
                            let first = row.id == rows.first?.id
                            let last = row.id == rows.last?.id
                            if !first && theme.kind != .material { Rule().padding(.horizontal, 16).background(theme.row) }
                            row.padding(.horizontal, 16).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .background(theme.row, in: shape(first: first, last: last))
                        }
                    }
                    .overlay {
                        if theme.kind == .helium {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(theme.outline, lineWidth: 1).allowsHitTesting(false)
                        }
                    }
                }
                if let footer {
                    Text(footer).font(theme.font(.footnote)).foregroundStyle(theme.secondary).padding(.horizontal, 16)
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        HStack(spacing: 8) {
            if theme.kind == .nothing { Circle().fill(theme.accent).frame(width: 6, height: 6) }
            Text(title).textCase(theme.kind == .nothing ? .uppercase : nil)
                .font(theme.kind == .helium ? theme.font(.subheadline, .semibold) : theme.label(.footnote))
                .foregroundStyle(theme.kind == .material ? theme.accent : theme.kind == .nothing ? theme.secondary : theme.text)
        }.padding(.horizontal, 16).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func shape(first: Bool, last: Bool) -> UnevenRoundedRectangle {
        let outer: CGFloat = theme.kind == .helium ? 12 : theme.kind == .nothing ? 24 : 20
        let inner: CGFloat = theme.kind == .material ? 4 : 0
        return UnevenRoundedRectangle(topLeadingRadius: first ? outer : inner, bottomLeadingRadius: last ? outer : inner,
                                      bottomTrailingRadius: last ? outer : inner, topTrailingRadius: first ? outer : inner)
    }
}

/// A row that does something when tapped.
struct RowButton: View {
    let title: String
    let icon: String
    var destructive = false
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.kind == .glass {
            Button(title, systemImage: icon, role: destructive ? .destructive : nil, action: action)
                .foregroundStyle(destructive ? theme.error : theme.accent)
        } else {
            Button(action: action) {
                HStack(spacing: 16) {
                    Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(width: 24)
                        .foregroundStyle(destructive ? theme.error : theme.secondary)
                    Text(title).foregroundStyle(destructive ? theme.error : theme.text)
                    Spacer(minLength: 0)
                }.frame(minHeight: 40).contentShape(Rectangle())
            }.buttonStyle(PressStyle())
        }
    }
}

/// One of several answers, with the theme's radio button.
struct ChoiceRow: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(theme.text)
                Spacer()
                mark
            }.frame(minHeight: theme.kind == .glass ? nil : 40).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var mark: some View {
        if theme.kind == .glass {
            if selected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(theme.accent) }
        } else {
            Circle().strokeBorder(selected ? theme.accent : theme.secondary, lineWidth: 2).frame(width: 20, height: 20)
                .overlay { if selected { Circle().fill(theme.accent).frame(width: 10, height: 10) } }
        }
    }
}

struct ThemeToggle: ToggleStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        if theme.kind == .glass {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        } else {
            Button {
                withAnimation(theme.move) { configuration.isOn.toggle() }
            } label: {
                HStack(spacing: 12) {
                    configuration.label.foregroundStyle(theme.text).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    track(configuration.isOn)
                }.frame(minHeight: 40).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .sensoryFeedback(.selection, trigger: configuration.isOn)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
            }
        }
    }

    @ViewBuilder private func track(_ on: Bool) -> some View {
        switch theme.kind {
        case .material:
            // A 52 by 32 track whose handle grows from 16 to 24.
            Capsule().fill(on ? theme.accent : theme.field)
                .overlay { Capsule().strokeBorder(on ? theme.accent : theme.secondary, lineWidth: 2) }
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? theme.onAccent : theme.secondary).frame(width: on ? 24 : 16, height: on ? 24 : 16)
                        .overlay {
                            if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.accent) }
                        }
                        .padding(on ? 4 : 8)
                }
                .frame(width: 52, height: 32)
        case .nothing:
            // Black and white, with a red dot when on.
            Capsule().fill(on ? theme.text : .clear)
                .overlay { Capsule().strokeBorder(on ? theme.text : theme.secondary, lineWidth: 1.5) }
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? theme.sheet : theme.secondary).frame(width: 20, height: 20)
                        .overlay { if on { Circle().fill(theme.accent).frame(width: 7, height: 7) } }
                        .padding(5)
                }
                .frame(width: 54, height: 30)
        case .helium, .glass:
            // Chromium's small settings switch.
            Capsule().fill(on ? theme.accent : theme.bar)
                .overlay { Capsule().strokeBorder(on ? theme.accent : theme.secondary, lineWidth: 1.5) }
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? theme.onAccent : theme.secondary).frame(width: on ? 16 : 12, height: on ? 16 : 12)
                        .padding(on ? 4 : 6)
                }
                .frame(width: 40, height: 24)
        }
    }
}

// MARK: Small parts

struct SearchBox: View {
    let prompt: String
    @Binding var text: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.secondary)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(theme.secondary))
                .font(theme.kind == .nothing ? theme.label(.subheadline) : theme.font(.body)).foregroundStyle(theme.text)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly)
                    .foregroundStyle(theme.secondary).buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16).frame(height: theme.kind == .material ? 48 : 42)
        .background(theme.kind == .nothing ? theme.page : theme.kind == .glass ? theme.tile : theme.field, in: shape)
        .overlay { if theme.kind == .nothing { shape.strokeBorder(theme.outline, lineWidth: 1) } }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: min(theme.radius, 24)) }
}

/// A switch between two views.
struct Segments: View {
    let options: [(title: String, value: Bool)]
    @Binding var selection: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.kind == .glass {
            Picker("Tabs", selection: $selection) {
                ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
            }.pickerStyle(.segmented)
        } else if theme.kind == .material {
            connected
        } else {
            let outer = RoundedRectangle(cornerRadius: theme.kind == .helium ? 10 : 20)
            HStack(spacing: 0) {
                ForEach(options, id: \.value) { option in
                    let on = option.value == selection
                    Button { selection = option.value } label: {
                        HStack(spacing: 6) {
                            Text(option.title).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .font(theme.label(.footnote)).foregroundStyle(on && theme.kind == .nothing ? theme.page : theme.text)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if on { chip } }.contentShape(Rectangle())
                    }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(height: 40).background(theme.kind == .helium ? theme.field : .clear).clipShape(outer)
            .overlay { if theme.kind != .helium { outer.strokeBorder(theme.outline, lineWidth: 1) } }
        }
    }

    /// Material's connected buttons. The chosen one is round, the others only at the ends.
    private var connected: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                let first = option.value == options.first?.value
                Button { selection = option.value } label: {
                    Text(option.title).lineLimit(1).minimumScaleFactor(0.8)
                        .font(theme.label(.footnote)).foregroundStyle(on ? theme.onAccent : theme.text)
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(on ? theme.accent : theme.field, in: UnevenRoundedRectangle(
                            topLeadingRadius: on || first ? 22 : 8, bottomLeadingRadius: on || first ? 22 : 8,
                            bottomTrailingRadius: on || !first ? 22 : 8, topTrailingRadius: on || !first ? 22 : 8))
                        .contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.frame(height: 44)
    }

    @ViewBuilder private var chip: some View {
        switch theme.kind {
        case .nothing: Capsule().fill(theme.text).padding(4)
        case .helium, .glass, .material: RoundedRectangle(cornerRadius: 7).fill(theme.page).padding(3)
        }
    }
}

/// Shown where a list has nothing in it.
struct EmptyNote: View {
    let title: String
    let icon: String
    var detail = ""
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 30, weight: .medium)).foregroundStyle(theme.secondary)
                .frame(width: 76, height: 76)
                .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.kind == .helium ? 14 : theme.kind == .material ? 24 : 38))
            Text(title).font(theme.title(22)).textCase(theme.kind == .nothing ? .uppercase : nil).foregroundStyle(theme.text)
            if !detail.isEmpty { Text(detail).font(theme.font(.subheadline)).foregroundStyle(theme.secondary) }
        }.multilineTextAlignment(.center).padding(32).accessibilityElement(children: .combine)
    }
}

/// Shows that something is loading.
struct Spinner: View {
    var color: Color?
    @Environment(\.theme) private var theme

    var body: some View {
        let paint = color ?? theme.accent
        Group {
            switch theme.kind {
            case .glass, .helium:
                ProgressView().tint(paint)
            case .material:
                ShapeLoader(color: paint, size: color == nil ? 38 : 22)
            case .nothing:
                TimelineView(.periodic(from: .now, by: 0.25)) { now in
                    let step = Int(now.date.timeIntervalSinceReferenceDate * 4) % 3
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { Circle().fill(paint).opacity($0 == step ? 1 : 0.3).frame(width: 7, height: 7) }
                    }
                }
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }
}
