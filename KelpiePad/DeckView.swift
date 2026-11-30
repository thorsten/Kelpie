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
    @AppStorage("soundNeedsYou") private var soundNeedsYou = false
    /// Minutes without news or a touch after which the screen is dimmed; 0 for never.
    @AppStorage("dimAfterMinutes") private var dimAfterMinutes = 0
    /// The hour from which the screen stays dimmed every day; -1 for no such hours.
    @AppStorage("dimFromHour") private var dimFromHour = -1
    /// The hour at which that ends.
    @AppStorage("dimUntilHour") private var dimUntilHour = 7
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The day (as a date's description) on which the expiry warning was closed; it
    /// comes back the next day.
    @AppStorage("profileWarningClosedOn") private var profileWarningClosedOn = ""
    /// Read once: the profile does not change while the app runs.
    private let profile = ProvisioningProfile.embedded()

    private func day(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }
    @State private var confirming: SpaceStatus?
    /// The spaces "stop all" was asked for, while its question is on screen.
    @State private var confirmingStopIdle: [String]?
    /// The space whose restart needs a yes first.
    @State private var confirmingRestart: SpaceStatus?
    /// The name of the space whose agents are listed in a sheet.
    @State private var showingAgents: String?
    private var l: Language { deck.language }

    /// An iPhone held upright is too narrow for buttons side by side: one column there,
    /// as many as fit everywhere else.
    private var isSingleColumn: Bool {
        horizontalSizeClass == .compact && verticalSizeClass == .regular
    }

    private var columns: [GridItem] {
        isSingleColumn
            ? [GridItem(.flexible(), spacing: 12)]
            : [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12)]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            notices
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(deck.spaces) { space in
                        SpaceButton(
                            space: space, l: l,
                            // A button as wide as the screen needs less height for its text.
                            minHeight: isSingleColumn ? 84 : 110,
                            isPending: deck.pending[space.space] != nil,
                            isFlashing: flashButtons && deck.flashing[space.space] != nil,
                            // A time that nobody keeps up to date would only mislead.
                            secondsInState: { deck.isConnected ? deck.secondsInState(space, at: $0) : nil },
                            // A long press on a running space offers the restart.
                            onRestart: space.state == .off || !deck.macCanRestart ? nil : {
                                if space.state.needsForce {
                                    confirmingRestart = space
                                } else {
                                    deck.restart(space)
                                }
                            },
                            onAction: { deck.runAction($0, in: space) },
                            onStart: { deck.start(space, with: $0) },
                            // With one agent the button already says everything.
                            onShowAgents: space.agents.count > 1 ? { showingAgents = space.space } : nil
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
        // Any tap counts as someone being there, also one that hits no button.
        .simultaneousGesture(TapGesture().onEnded { deck.userDidInteract() })
        .overlay {
            if deck.isQuiet {
                // Darker still than the backlight alone, and the first tap only wakes
                // the screen: it must not land on a button and stop a space.
                Color.black.opacity(0.6)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { deck.userDidInteract() }
                    .accessibilityLabel(l.pick("Bildschirm aufwecken", "Wake the screen"))
                    .accessibilityAddTraits(.isButton)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: deck.isQuiet)
        .onChange(of: dimAfterMinutes, initial: true) {
            deck.dimAfter = dimAfterMinutes > 0 ? .seconds(dimAfterMinutes * 60) : nil
        }
        .onChange(of: dimFromHour, initial: true) { applyDimHours() }
        .onChange(of: dimUntilHour) { applyDimHours() }
        .onChange(of: deck.isQuiet, initial: true) { applyDimming() }
        // The brightness belongs to the whole iPad: give it back when the app steps aside.
        .onChange(of: scenePhase) { applyDimming() }
        .alert(
            confirming?.stopQuestion(l, canInterrupt: deck.macCanInterrupt).title ?? "",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            presenting: confirming
        ) { space in
            Button(Wording.stopAnyway(l), role: .destructive) { deck.toggle(space, force: true) }
            // Only for a working agent: one that waits for you would lose its question.
            if space.state == .busy, deck.macCanInterrupt {
                Button(Wording.interruptOnly(l)) { deck.interrupt(space) }
            }
            Button(Wording.cancel(l), role: .cancel) {}
        } message: { space in
            Text(space.stopQuestion(l, canInterrupt: deck.macCanInterrupt).text)
        }
        .alert(
            confirmingRestart?.restartQuestion(l).title ?? "",
            isPresented: Binding(get: { confirmingRestart != nil }, set: { if !$0 { confirmingRestart = nil } }),
            presenting: confirmingRestart
        ) { space in
            Button(Wording.restartAnyway(l), role: .destructive) { deck.restart(space, force: true) }
            Button(Wording.cancel(l), role: .cancel) {}
        } message: { space in
            Text(space.restartQuestion(l).text)
        }
        .alert(
            Wording.stopIdleQuestion(confirmingStopIdle ?? [], l).title,
            isPresented: Binding(get: { confirmingStopIdle != nil }, set: { if !$0 { confirmingStopIdle = nil } }),
            presenting: confirmingStopIdle
        ) { names in
            Button(Wording.stop(l), role: .destructive) { deck.stopIdle(names) }
            Button(Wording.cancel(l), role: .cancel) {}
        } message: { names in
            Text(Wording.stopIdleQuestion(names, l).text)
        }
        .sheet(
            isPresented: Binding(get: { showingAgents != nil }, set: { if !$0 { showingAgents = nil } })
        ) {
            if let name = showingAgents {
                AgentsSheet(deck: deck, name: name) { showingAgents = nil }
            }
        }
        .onChange(of: deck.isConnected, initial: true) { applyIdleTimer() }
        .onChange(of: keepAwake) { applyIdleTimer() }
        // Switching it on plays the tone once, so you know what to listen for.
        .onChange(of: soundNeedsYou) { if soundNeedsYou { ChimePlayer.shared.play() } }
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

    /// "iPad" or "iPhone".
    private var thisDevice: String {
        Wording.device(UIDevice.current.userInterfaceIdiom == .phone ? DeckProtocol.devicePhone : DeckProtocol.devicePad)
    }

    private func applyDimHours() {
        deck.dimHours = dimFromHour >= 0 ? QuietHours(from: dimFromHour * 60, until: dimUntilHour * 60) : nil
    }

    /// A full hour as the clock shows it: "22:00".
    private func hourLabel(_ hour: Int) -> String {
        "\(hour):00"
    }

    private func applyDimming() {
        ScreenDimmer.shared.set(dimmed: deck.isQuiet && scenePhase == .active)
    }

    private func applyIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepAwake && deck.isConnected
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: deck.isConnected ? "cable.connector" : "cable.connector.slash")
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.isConnected
                    ? l.pick("Mac verbunden", "Mac connected")
                    : l.pick("Mac nicht verbunden", "Mac not connected"))
                    .font(.headline)
                if let name = deck.macName {
                    Text(name).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Wording.activeCount(deck.activeCount, of: deck.spaces.count, l))
                .font(.subheadline)
                .monospacedDigit()
            Menu {
                Toggle(l.pick("Bildschirm anlassen, solange verbunden", "Keep the screen on while connected"), isOn: $keepAwake)
                Toggle(l.pick("Tasten aufleuchten lassen, wenn sich etwas tut", "Let buttons pulse when something happens"), isOn: $flashButtons)
                Toggle(l.pick("Ton, wenn ein Space dich braucht", "Sound when a space needs you"), isOn: $soundNeedsYou)
                Picker(l.pick("Abdunkeln, wenn sich nichts tut", "Dim when nothing happens"), selection: $dimAfterMinutes) {
                    Text(l.pick("nie", "never")).tag(0)
                    Text(l.pick("nach 5 Minuten", "after 5 minutes")).tag(5)
                    Text(l.pick("nach 15 Minuten", "after 15 minutes")).tag(15)
                    Text(l.pick("nach 1 Stunde", "after 1 hour")).tag(60)
                }
                .pickerStyle(.menu)
                Picker(l.pick("Immer abdunkeln ab", "Always dim from"), selection: $dimFromHour) {
                    Text(l.pick("nie", "never")).tag(-1)
                    ForEach(0..<24, id: \.self) { hour in
                        Text(l.pick("\(hourLabel(hour)) Uhr", hourLabel(hour))).tag(hour)
                    }
                }
                .pickerStyle(.menu)
                if dimFromHour >= 0 {
                    Picker(l.pick("… bis", "… until"), selection: $dimUntilHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(l.pick("\(hourLabel(hour)) Uhr", hourLabel(hour))).tag(hour)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if deck.macCanStopIdle {
                    Section {
                        Button(Wording.stopIdle(l) + " …", role: .destructive) {
                            confirmingStopIdle = deck.idleNames
                        }
                        .disabled(!deck.canToggle || deck.idleNames.isEmpty)
                    }
                }
                Section {
                    Text(appInfo)
                    if let profile {
                        Text(l.pick(
                            "Installiert bis \(profile.expiryDate(l))", "Installed until \(profile.expiryDate(l))"
                        ))
                    }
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
            Notice(
                text: l.pick(
                    "Port \(DeckProtocol.port) lässt sich nicht öffnen: \(listenerProblem)",
                    "Port \(DeckProtocol.port) cannot be opened: \(listenerProblem)"
                ),
                l: l, onDismiss: nil
            )
        }
        if let theirs = deck.mismatchedVersion {
            Notice(
                text: l.pick(
                    "Versionen passen nicht zusammen: Mac spricht Protokoll \(theirs), dieses \(thisDevice) \(DeckProtocol.version). Es wird nichts geschaltet.",
                    "Versions do not match: the Mac speaks protocol \(theirs), this \(thisDevice) \(DeckProtocol.version). Nothing is toggled."
                ),
                l: l, onDismiss: nil
            )
        }
        if let banner = deck.banner {
            Notice(text: banner, l: l) { deck.banner = nil }
        }
        if let note = deck.note {
            Notice(text: note, l: l, isGood: true) { deck.note = nil }
        }
        if let warning = profile?.warning(at: Date(), l), profileWarningClosedOn != day(Date()) {
            Notice(text: warning, l: l) { profileWarningClosedOn = day(Date()) }
        }
    }
}

private struct Notice: View {
    let text: String
    let l: Language
    /// Good news (an action that is done) instead of a problem.
    var isGood = false
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button(l.pick("Schließen", "Close"), systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
            }
        }
        .font(.callout)
        .padding(12)
        .background(
            isGood ? Color(red: 0.10, green: 0.34, blue: 0.18) : Color(red: 0.45, green: 0.12, blue: 0.12),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}

private struct SpaceButton: View {
    let space: SpaceStatus
    let l: Language
    let minHeight: CGFloat
    let isPending: Bool
    let isFlashing: Bool
    /// For how long the space has been in its state at the given moment, if known.
    let secondsInState: (Date) -> Int?
    /// Nil where a restart is not on offer.
    let onRestart: (() -> Void)?
    /// Runs the action of that name; the names come from the space.
    let onAction: (String) -> Void
    /// Starts the space with the agent of that name; the names come from the space.
    let onStart: (String) -> Void
    /// Opens the list of the space's agents; nil where there is nothing to list.
    let onShowAgents: (() -> Void)?
    let action: () -> Void
    @State private var pulse = false

    /// Lets a long name wrap after a dot or hyphen instead of being hyphenated in the
    /// middle of a domain ("www.phpmyfaq.-de").
    private func breakable(_ name: String) -> String {
        name.replacingOccurrences(of: ".", with: ".\u{200B}")
            .replacingOccurrences(of: "-", with: "-\u{200B}")
    }

    /// What VoiceOver says for the button.
    private var spokenLabel: String {
        var parts = [space.space, isPending ? l.pick("wird geschaltet", "toggling") : space.stateLabel(l)]
        if let hint = space.hint(l) { parts.append(hint) }
        if space.agents.count > 1 { parts.append(Wording.agentCount(space.agents.count)) }
        if let progress = space.progress { parts.append("\(progress) %") }
        if let running = space.running {
            parts.append(l.pick("„\(running)“ läuft", "'\(running)' is running"))
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading) {
                HStack(alignment: .top, spacing: 6) {
                    Text(breakable(space.space))
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    // More agents than the one the button speaks for.
                    if space.agents.count > 1 {
                        Label("\(space.agents.count)", systemImage: "person.2.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.2), in: Capsule())
                            .accessibilityHidden(true)
                    }
                    // The space's own symbol, to find it by shape. A name this iPadOS
                    // has no symbol for shows nothing.
                    if let icon = space.icon, UIImage(systemName: icon) != nil {
                        Image(systemName: icon)
                            .font(.title2)
                            .opacity(0.85)
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 4)
                if let running = space.running {
                    Text(Wording.actionRunning(running))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                if !isPending, let hint = space.hint(l) {
                    Text(hint)
                        .font(.caption)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .opacity(0.85)
                }
                // Redrawn regularly so the minutes move on without news from the Mac.
                TimelineView(.periodic(from: .now, by: 10)) { timeline in
                    Text(isPending ? "…" : space.stateLabel(l, secondsInState: secondsInState(timeline.date)))
                        .font(.subheadline.weight(space.state == .blocked ? .semibold : .regular))
                        .monospacedDigit()
                        .opacity(0.85)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .background(space.state.color)
            // How far the agent says it is, as a thin bar along the bottom edge.
            .overlay(alignment: .bottom) {
                if !isPending, let progress = space.progress {
                    ProgressBar(fraction: Double(progress) / 100)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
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
        .contextMenu {
            if let onShowAgents {
                Button(Wording.showAgents(l), systemImage: "person.2", action: onShowAgents)
            }
            if let onRestart {
                Button(Wording.restart(l), systemImage: "arrow.clockwise", action: onRestart)
            }
            if space.state == .off, let starters = space.starters, !starters.isEmpty {
                // A tap starts the usual agent; these are the others.
                Section(Wording.startWith(l)) {
                    ForEach(starters, id: \.self) { name in
                        Button(name, systemImage: "play.circle") { onStart(name) }
                    }
                }
            }
            if let actions = space.actions, !actions.isEmpty {
                // Whatever the space's state: an action does not touch the agent.
                Section(Wording.actions(l)) {
                    ForEach(actions, id: \.self) { name in
                        // A different sign for what is typed into a tab of the space.
                        Button(name, systemImage: space.typed?.contains(name) == true ? "terminal" : "play") {
                            onAction(name)
                        }
                            .disabled(space.running != nil)
                    }
                }
            }
        }
        .disabled(isPending)
        .accessibilityLabel(spokenLabel)
    }
}

private struct ProgressBar: View {
    /// 0 to 1.
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.2))
                Rectangle().fill(.white.opacity(0.85))
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 5)
        .animation(.default, value: fraction)
        .accessibilityHidden(true)
    }
}
