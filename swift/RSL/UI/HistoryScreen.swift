import SwiftUI

enum ConversationOverlay: Equatable {
    case menu, history, settings, voices, help
    case message(String)

    var heading: String {
        switch self {
        case .menu: return "Меню"
        case .history: return "История"
        case .settings: return "Настройки"
        case .voices: return "Голос"
        case .help: return "Как общаться"
        case .message: return ""
        }
    }

    var parent: ConversationOverlay? {
        switch self {
        case .menu, .message: return nil
        case .voices: return .settings
        case .history, .settings, .help: return .menu
        }
    }
}

struct ConversationSheet: View {
    @ObservedObject var model: ChatModel
    let overlay: ConversationOverlay
    let height: CGFloat
    let navigate: (ConversationOverlay?) -> Void
    let newChat: () -> Void
    let selectChat: (UUID) -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                if let parent = overlay.parent {
                    CircleAction(icon: "ArrowLeft", label: "Назад", diameter: 44) { navigate(parent) }
                }
                Text(overlay.heading)
                    .font(Typeface.font(27, relativeTo: .title, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 10)
                CircleAction(icon: "X", label: "Закрыть меню", diameter: 44) { navigate(nil) }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch overlay {
                    case .menu: menu
                    case .history: history
                    case .settings: settings
                    case .voices: voices
                    case .help: help
                    case .message: EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(overlay)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .frame(maxHeight: min(max(90, height - 122), panelHeight))
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: 570)
        .foregroundStyle(Palette.ink)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40)
                .fill(Palette.paper)
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityAddTraits(.isModal)
        .onChange(of: overlay) { _, next in
            if next != .history { query = "" }
        }
    }

    private var panelHeight: CGFloat {
        switch overlay {
        case .menu: return 263
        case .history: return 470
        case .settings: return 420
        case .voices: return 300
        case .help: return 510
        case .message: return 0
        }
    }

    private var menu: some View {
        Group {
            row("Новый диалог", icon: "Plus", action: newChat)
                .accessibilityIdentifier("new-chat")
            row("История", icon: "History") { navigate(.history) }
            row("Настройки", icon: "Settings") { navigate(.settings) }
            row("Как общаться", icon: "CircleHelp") { navigate(.help) }
        }
    }

    private var filtered: [StoredChat] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.chats.reversed().filter { chat in
            guard !chat.isEmpty || model.hasDraft(in: chat.id) else { return false }
            return term.isEmpty || chat.title.localizedCaseInsensitiveContains(term) ||
                chat.lines.contains { $0.text.localizedCaseInsensitiveContains(term) }
        }
    }

    private var history: some View {
        let results = filtered
        return LazyVStack(alignment: .leading, spacing: 0) {
            TextField("Поиск по истории", text: $query,
                      prompt: Text("Поиск по истории").foregroundColor(Palette.muted))
                .font(Typeface.font(18))
                .padding(.horizontal, 15)
                .frame(minHeight: 52)
                .background(Palette.incoming, in: Capsule())
                .padding(.bottom, 16)
                .accessibilityIdentifier("history-search")
            if results.isEmpty {
                Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Здесь будут завершённые диалоги" : "Ничего не найдено")
                    .font(Typeface.font(16))
                    .foregroundStyle(Palette.muted)
                    .padding(.vertical, 16)
            } else {
                ForEach(results) { item in
                    row(item.title, icon: "MessageCircle") { selectChat(item.id) }
                }
            }
        }
    }

    private var settings: some View {
        Group {
            toggle("Озвучивать перевод", icon: "Volume2", isOn: Binding(
                get: { model.sound }, set: { if model.sound != $0 { model.toggleSound() } }))
            toggle("Только на устройстве", icon: "Smartphone", isOn: Binding(
                get: { model.localOnly }, set: model.setLocalOnly))
            row("Голос", icon: "AudioLines", detail: model.voice.spokenName) { navigate(.voices) }

            Text("Размер реплик").font(Typeface.font(18)).padding(.top, 18).padding(.bottom, 10)
            HStack(spacing: 0) {
                ForEach(MessageSize.allCases, id: \.rawValue) { size in
                    Button { model.chooseMessageSize(size) } label: {
                        Text("А").font(Typeface.font(CGFloat(size.rawValue), weight: .semibold))
                            .foregroundStyle(size == model.messageSize ? .white : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(size == model.messageSize ? Palette.accent : .clear, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(size.name + " размер реплик")
                    .accessibilityAddTraits(size == model.messageSize ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Palette.incoming, in: Capsule())
            Text("Моя семья").font(Typeface.font(CGFloat(model.messageSize.rawValue)))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityHidden(true)
            row("Как общаться", icon: "CircleHelp") { navigate(.help) }
        }
    }

    private var voices: some View {
        Group {
            ForEach(Speaker.Voice.allCases, id: \.rawValue) { voice in
                row(voice.spokenName, icon: "AudioLines", selected: voice == model.voice, choice: true) {
                    model.chooseVoice(voice)
                }
            }
            Button {
                model.speaker.stop()
                if !Launch.noAudio { model.speaker.say("Здравствуйте! Это ТОЛО.", force: true) }
            } label: {
                HStack(spacing: 9) {
                    ToloIcon(name: "Volume2")
                    Text("Послушать").font(Typeface.font(19, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(Palette.accent, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .disabled(!model.speechAvailable)
            .opacity(model.speechAvailable ? 1 : 0.55)
            .padding(.top, 14)
            if !Speaker.hasVoice(model.voice) {
                Text(model.speechAvailable
                     ? "Этот голос не установлен. Будет использован доступный русский голос."
                     : "На устройстве нет русского голоса.")
                    .font(Typeface.font(16))
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 10)
            }
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 18) {
            helpItem("Жесты", "Держите лицо и руки в кадре. Между жестами делайте паузу.")
            helpItem("Переписка", "Нажмите «Весь диалог» или смахните вверх. Кнопка «Камера» вернёт вас к жестам.")
            helpItem("Голос", "Дайте собеседнику ответить. Проверьте текст и нажмите «Отправить».")
            helpItem("Текст", "Напишите ответ. Нажмите на реплику, чтобы показать её крупно и озвучить.")
            Link("Модель easy_sign · ai-forever · CC BY-SA 4.0", destination: URL(string: "https://github.com/ai-forever/easy_sign")!)
                .font(Typeface.font(15))
                .foregroundStyle(Palette.accent)
        }
        .padding(.top, 4)
    }

    private func helpItem(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Typeface.font(18, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(Typeface.font(18))
        }
    }

    private func row(_ title: String, icon: String, detail: String? = nil,
                     selected: Bool = false, choice: Bool = false, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Divider()
            Button(action: action) {
                HStack(spacing: 14) {
                    ToloIcon(name: icon, size: 22)
                    Text(title).font(Typeface.font(19)).frame(maxWidth: .infinity, alignment: .leading)
                    if let detail { Text(detail).font(Typeface.font(17)).foregroundStyle(Palette.muted) }
                    if !choice || selected {
                        ToloIcon(name: selected ? "Check" : "ChevronRight", size: 21)
                            .foregroundStyle(Palette.muted)
                    }
                }
                .foregroundStyle(Palette.ink)
                .padding(.vertical, 12)
                .frame(minHeight: 63)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(detail.map { title + ", " + $0 } ?? title)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func toggle(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Divider()
            Toggle(isOn: isOn) {
                HStack(spacing: 14) {
                    ToloIcon(name: icon, size: 22)
                    Text(title).font(Typeface.font(19))
                }
            }
            .tint(Palette.accent)
            .padding(.vertical, 12)
            .frame(minHeight: 63)
        }
    }
}
