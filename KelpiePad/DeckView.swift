import KelpieKit
import KelpiePadCore
import SwiftUI
import UIKit

extension SpaceState {
    var color: Color {
        switch self {
        case .off: Color(white: 0.22)
        case .idle: Color(red: 0.12, green: 0.48, blue: 0.24)
        case .busy: Color(red: 0.70, green: 0.42, blue: 0.0)
        case .blocked: Color(red: 0.72, green: 0.16, blue: 0.14)
        }
    }
}

struct DeckView: View {
    let deck: DeckModel
    let listenerProblem: String?
    @AppStorage("keepAwake") private var keepAwake = true
    @AppStorage("flashButtons") private var flashButtons = true
    @State private var confirming: SpaceStatus?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            header
            notices
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(deck.spaces) { space in
                        SpaceButton(
                            space: space, isPending: deck.pending[space.space] != nil,
                            isFlashing: flashButtons && deck.flashing[space.space] != nil
                        ) {
                            if space.state.needsForce {
                                confirming = space
                            } else {
                                deck.toggle(space)
                            }
                        }
                    }
                }
                .padding(14)
                // Buttons glide to their new place when the Mac reorders them.
                .animation(.default, value: deck.spaces.map(\.space))
            }
            .disabled(!deck.canToggle)
            .opacity(deck.isConnected ? 1 : 0.4)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .alert(
            confirming?.stopQuestion.title ?? "",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            presenting: confirming
        ) { space in
            Button("Trotzdem beenden", role: .destructive) { deck.toggle(space, force: true) }
            Button("Abbrechen", role: .cancel) {}
        } message: { space in
            Text(space.stopQuestion.text)
        }
        .onChange(of: deck.isConnected, initial: true) { applyIdleTimer() }
        .onChange(of: keepAwake) { applyIdleTimer() }
    }

    /// Version and copyright as built into the app's Info.plist.
    private var appInfo: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let copyright = info["NSHumanReadableCopyright"] as? String ?? ""
        // Written by Scripts/stamp-commit.sh; tells builds of the same version apart.
        let commit = (info["KelpieCommit"] as? String).map { " (\($0))" } ?? ""
        return "Kelpie \(version)\(commit) · \(copyright)"
    }

    private func applyIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepAwake && deck.isConnected
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: deck.isConnected ? "cable.connector" : "cable.connector.slash")
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.isConnected ? "Mac verbunden" : "Mac nicht verbunden")
                    .font(.headline)
                if let name = deck.macName {
                    Text(name).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(deck.activeCount) von \(deck.spaces.count) aktiv")
                .font(.subheadline)
                .monospacedDigit()
            Menu {
                Toggle("Bildschirm anlassen, solange verbunden", isOn: $keepAwake)
                Toggle("Tasten aufleuchten lassen, wenn sich etwas tut", isOn: $flashButtons)
                Section {
                    Text(appInfo)
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
        }
        .foregroundStyle(deck.isConnected ? Color.primary : Color(red: 1, green: 0.4, blue: 0.4))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var notices: some View {
        if let listenerProblem {
            Notice(text: listenerProblem, onDismiss: nil)
        }
        if let theirs = deck.mismatchedVersion {
            Notice(
                text: "Versionen passen nicht zusammen: Mac spricht Protokoll \(theirs), dieses iPad \(DeckProtocol.version). Es wird nichts geschaltet.",
                onDismiss: nil
            )
        }
        if let banner = deck.banner {
            Notice(text: banner) { deck.banner = nil }
        }
    }
}

private struct Notice: View {
    let text: String
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button("Schließen", systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
            }
        }
        .font(.callout)
        .padding(12)
        .background(Color(red: 0.45, green: 0.12, blue: 0.12), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}

private struct SpaceButton: View {
    let space: SpaceStatus
    let isPending: Bool
    let isFlashing: Bool
    let action: () -> Void
    @State private var pulse = false

    /// Lets a long name wrap after a dot or hyphen instead of being hyphenated in the
    /// middle of a domain ("www.phpmyfaq.-de").
    private func breakable(_ name: String) -> String {
        name.replacingOccurrences(of: ".", with: ".\u{200B}")
            .replacingOccurrences(of: "-", with: "-\u{200B}")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading) {
                Text(breakable(space.space))
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if !isPending, let hint = space.hint {
                    Text(hint)
                        .font(.caption)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .opacity(0.85)
                }
                Text(isPending ? "…" : space.stateLabel)
                    .font(.subheadline.weight(space.state == .blocked ? .semibold : .regular))
                    .opacity(0.85)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .background(space.state.color, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.white)
            .opacity(isPending ? 0.5 : 1)
            // Draws attention when the space starts to need you or its agent finished.
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.white, lineWidth: 4)
                    .opacity(isFlashing ? (pulse ? 0.95 : 0.15) : 0)
            }
            .scaleEffect(isFlashing && pulse ? 1.03 : 1)
            .onChange(of: isFlashing, initial: true) {
                if isFlashing {
                    withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { pulse = true }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { pulse = false }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isPending)
        .accessibilityLabel(
            "\(space.space), \(isPending ? "wird geschaltet" : space.stateLabel)"
                + (space.hint.map { ", \($0)" } ?? "")
        )
    }
}
