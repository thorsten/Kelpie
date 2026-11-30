import KelpieKit
import KelpiePadCore
import SwiftUI

/// Every agent of one space with its state and text. The button shows only the one the
/// space's state comes from. The list follows the Mac's news while it is open.
struct AgentsSheet: View {
    let deck: DeckModel
    /// The space's name; its agents are looked up anew with every `status`.
    let name: String
    let close: () -> Void

    private var l: Language { deck.language }
    private var agents: [AgentStatus] {
        deck.spaces.first { $0.space == name }?.agents ?? []
    }

    var body: some View {
        NavigationStack {
            Group {
                if agents.isEmpty {
                    ContentUnavailableView(
                        l.pick("Hier läuft kein Agent", "No agent runs here"), systemImage: "moon.zzz"
                    )
                } else {
                    List {
                        Section {
                            ForEach(agents, id: \.address) { agent in
                                AgentRow(agent: agent, l: l)
                            }
                        } footer: {
                            if !deck.isConnected {
                                Text(l.pick(
                                    "Der Mac ist nicht verbunden; das ist der letzte bekannte Stand.",
                                    "The Mac is not connected; this is the last known state."
                                ))
                            }
                        }
                    }
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Wording.done(l), action: close)
                }
            }
        }
        // Reading the list is no reason to let the screen dim.
        .onAppear { deck.userDidInteract() }
    }
}

private struct AgentRow: View {
    let agent: AgentStatus
    let l: Language

    /// "working · 40 %"
    private var stateLine: String {
        var parts = [agent.stateLabel(l)]
        if let progress = agent.shownProgress { parts.append("\(progress) %") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(agent.state.color)
                .frame(width: 14, height: 14)
                .padding(.top, 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(agent.agent).font(.headline)
                    Spacer()
                    if let place = agent.place(l) {
                        Text(place).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Text(stateLine)
                    .font(.subheadline.weight(agent.state == .blocked ? .semibold : .regular))
                    .monospacedDigit()
                if let hint = agent.hint(l) {
                    Text(hint).font(.callout).foregroundStyle(.secondary).lineLimit(4)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
