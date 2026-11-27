import SwiftUI

/// Settings: an icon and a few words for each thing.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var calendar: CalendarBridge
    @Local private var said: String?
    @Local private var refresh = 0
    @Local private var opensAtLogin = SMAppServiceBridge.isEnabled
    @Local private var clientText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("settings").font(Theme.title).padding(.top, 30)
                if let said {
                    Label(said, systemImage: "info.circle").font(Theme.small).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                calendarSection
                Hairline()
                MailSection(model: model, mail: model.mail, calendar: calendar)
                Hairline()
                CanvasSection(canvas: model.canvas)
                Hairline()
                PhoneSection(phone: model.phone)
                Hairline()
                agentsSection
                Hairline()
                autosortSection
                Hairline()
                generalSection
                Hairline()
                dataSection
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 36)
            .id(refresh)
        }
        .frame(minWidth: 480, minHeight: 520)
        .background(Theme.paper)
        .font(Theme.font(15))
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
    }

    // MARK: - pieces

    private func section(_ title: String, _ icon: String) -> some View {
        Label { Text(title).font(Theme.font(19, bold: true)) } icon: { Image(systemName: icon).foregroundStyle(Theme.accent) }
    }

    /// An icon, a few words (and fewer beneath, maybe), and what to do on the right.
    private func row<Trailing: View>(_ icon: String, _ words: String, hint: String? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(words).font(Theme.font(15))
                if let hint { Text(hint).font(Theme.font(12.5)).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }

    private func switchRow(_ icon: String, _ words: String, hint: String? = nil, _ on: Binding<Bool>) -> some View {
        row(icon, words, hint: hint) { Toggle("", isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden() }
    }

    private func open(_ link: String) -> some View {
        Quiet(label: "open", symbol: "arrow.up.right") { if let url = URL(string: link) { NSWorkspace.shared.open(url) } }
    }

    // MARK: - google calendar

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("google calendar", "calendar")
            switch calendar.state {
            case .setUp:
                row("wrench.and.screwdriver", "set up, once", hint: "in google cloud") { EmptyView() }
                VStack(alignment: .leading, spacing: 8) {
                    row("power", "calendar api on") { open("https://console.cloud.google.com/apis/library/calendar-json.googleapis.com") }
                    row("person.2", "audience: external, add you, publish") { open("https://console.cloud.google.com/auth/audience") }
                    row("key", "new desktop client, its json") { open("https://console.cloud.google.com/auth/clients") }
                    row("doc.on.clipboard", "paste it here, then connect") { EmptyView() }
                }
                .padding(.leading, 28)
                clientField
            case .signedOut:
                row("link", "connect google calendar", hint: "signs in in your browser") {
                    Quiet(label: "connect", tint: Theme.ink) { calendar.connect() }
                }
                clientField
            case .signingIn:
                row("hourglass", "finish signing in, in your browser") { EmptyView() }
            case .connected:
                row("checkmark.circle", "connected") { Quiet(label: "disconnect") { calendar.disconnect() } }
                switchRow("eye", "events beside tasks", Binding(get: { calendar.showEvents }, set: { calendar.showEvents = $0 }))
                if !calendar.calendars.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(calendar.calendars) { cal in
                            CalendarSwitch(calendar: calendar, info: cal, name: calendarName(cal))
                        }
                    }
                    .padding(.leading, 28)
                }
                switchRow("tray.and.arrow.down", "“todo:” events → tasks", hint: "the event stays as it is",
                          Binding(get: { calendar.importTodos }, set: { calendar.importTodos = $0 }))
                row("doc.text", "your calendar rules") {
                    Quiet(label: "read") { CalendarGuide.write(); NSWorkspace.shared.open(CalendarGuide.file) }
                    Quiet(label: "file") { model.reveal(CalendarRules.file) }
                }
            }
        }
    }

    /// "✩ a academic" from the rules, else its name.
    private func calendarName(_ cal: CalInfo) -> String {
        guard let google = calendar.google.first(where: { $0.id == cal.id }), let sub = calendar.rules.sub(for: google) else { return cal.title.lowercased() }
        let rest = Mark(cal.title)?.rest ?? cal.title
        return sub.key == "♡" ? "primary" : (rest.isEmpty ? "" : rest.lowercased() + " ") + sub.about
    }

    private var clientField: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $clientText)
                .font(Theme.font(13))
                .scrollContentBackground(.hidden)
                .frame(height: 50)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
            HStack(spacing: 16) {
                Quiet(label: "save", symbol: "key", tint: Theme.ink) {
                    if calendar.saveClient(clientText) {
                        clientText = ""
                        said = "saved, for you alone. now connect."
                    } else {
                        said = "that isn't a google client. paste its json."
                    }
                }
                if GoogleAuth.client != nil, calendar.state != .connected {
                    Quiet(label: "connect", symbol: "link", tint: Theme.ink) { calendar.connect() }
                }
            }
        }
        .padding(.leading, 28)
    }

    // MARK: - agents

    private var agentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("agents", "sparkles")
            connection("bubble.left.and.text.bubble.right", "claude desktop", hint: "reopen claude after", Integrations.claudeDesktopConnected) {
                try Integrations.connectClaudeDesktop()
                return "linked. reopen claude."
            }
            connection("terminal", "claude code", Integrations.claudeCodeConnected) {
                try Integrations.connectClaudeCode()
                return "linked to claude code."
            }
            connection("m.circle", "muse code", Integrations.museCodeConnected) {
                try Integrations.connectMuseCode()
                return "linked to muse code."
            }
            connection("chevron.left.forwardslash.chevron.right", "toyl command", hint: "toyl --help", Integrations.commandInstalled) {
                try Integrations.installCommand()
                return "toyl is ready in new terminals."
            }
            row("calendar.badge.plus", "instinct and muse", hint: "a “todo: …” event on your calendar, or email") { EmptyView() }
            row("doc.text", "files for agents") {
                Quiet(label: "toyl.md") { NSWorkspace.shared.open(Paths.markdown) }
                Quiet(label: "agents.md") { AgentDocs.write(); NSWorkspace.shared.open(Paths.agents) }
                Quiet(label: "folder") { model.reveal(Paths.data) }
            }
        }
    }

    private func connection(_ icon: String, _ name: String, hint: String? = nil, _ linked: Bool, _ link: @escaping () throws -> String) -> some View {
        row(icon, name, hint: hint) {
            if linked {
                Label("linked", systemImage: "checkmark").font(Theme.small).foregroundStyle(Theme.accent)
            } else {
                Quiet(label: "link", tint: Theme.ink) {
                    // Off the main thread: a slow `claude` mustn't hold the window (or look like a freeze).
                    said = "linking…"
                    Thread.detachNewThread {
                        let result: String
                        do { result = try link() } catch { result = "\(error)" }
                        DispatchQueue.main.async {
                            said = result
                            refresh += 1
                        }
                    }
                }
            }
        }
    }

    // MARK: - autosort

    private var autosortSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("autosort", "wand.and.stars")
            switchRow("arrow.triangle.branch", "file new tasks for me", hint: "only when it's sure", $model.suggestWhileTyping)
            row("apple.intelligence", OnDevice.isAvailable ? "apple intelligence on" : "apple intelligence off",
                hint: OnDevice.isAvailable ? "asks it when unsure · makes sublists" : "turn it on for sublists") { EmptyView() }
        }
    }

    // MARK: - general

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("general", "gearshape")
            switchRow("power", "open at login", Binding(get: { opensAtLogin }, set: { SMAppServiceBridge.set($0); opensAtLogin = SMAppServiceBridge.isEnabled }))
            switchRow("textformat.abc", "my typing in lowercase too", $model.lowercaseAll)
            row("timer", "focus timer") {
                Picker("", selection: Binding(get: { Int(model.timers.defaultMinutes) }, set: { Paths.defaults.set(Double($0), forKey: TimerEngine.defaultMinutesKey); refresh += 1 })) {
                    ForEach(TimerEngine.presets, id: \.self) { Text(Format.minutes($0)).tag($0) }
                }
                .labelsHidden()
                .frame(width: 90)
            }
            row("calendar", "weeks start") {
                Picker("", selection: Binding(get: { model.snap.weekStart }, set: { start in
                    model.store.change("week start") { doc in
                        var settings = doc.json["settings"] as? [String: Any] ?? [:]
                        settings["weekStart"] = start
                        doc.json["settings"] = settings
                    }
                })) {
                    Text("monday").tag(1)
                    Text("sunday").tag(0)
                }
                .labelsHidden()
                .frame(width: 110)
            }
            row("keyboard", "⌘⌥X add from anywhere", hint: "⌘1–5 places · ⌘K check off · ⇧⌘T timer") { EmptyView() }
        }
    }

    // MARK: - data

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("your data", "externaldrive")
            row("lock", "all on this mac", hint: "backups every 10 min · a copy a day") {
                Quiet(label: "folder", symbol: "folder") { model.reveal(Paths.data) }
            }
        }
    }
}

/// A calendar, shown in toyl or not: the whole row is the switch (click anywhere on it).
struct CalendarSwitch: View {
    @ObservedObject var calendar: CalendarBridge
    let info: CalInfo
    let name: String
    @Local private var hovering = false

    var body: some View {
        let on = calendar.shownIds.contains(info.id)
        Button {
            calendar.setShown(info.id, !on)
        } label: {
            HStack(spacing: 8) {
                CalendarMark(title: info.title, color: info.color).frame(width: 18)
                Text(name).font(Theme.font(15)).foregroundStyle(on ? Theme.ink : Theme.secondary)
                if !info.labels.isEmpty {
                    Image(systemName: "tag").font(.system(size: 9)).foregroundStyle(Theme.faint)
                    Text("\(info.labels.count)").font(Theme.font(12.5)).foregroundStyle(Theme.faint)
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(on ? Theme.accent : Theme.faint)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(info.labels.map(\.name).filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// Pulling important email: Gmail (through the Google sign-in), Outlook (its own), and what
/// counts.
struct MailSection: View {
    @ObservedObject var model: AppModel
    @ObservedObject var mail: MailBridge
    @ObservedObject var calendar: CalendarBridge
    @Local private var clientText = ""
    @Local private var bad = false
    @Local private var trustText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text("email").font(Theme.font(19, bold: true)) } icon: { Image(systemName: "envelope").foregroundStyle(Theme.accent) }
            line("shippingbox", "packages, deadlines, things to do", hint: "the rest stays in your inbox") { EmptyView() }
            gmail
            outlook
            handOff
            if OnDevice.isAvailable {
                line("apple.intelligence", "ask apple intelligence too", hint: "for mail flagged important") {
                    Toggle("", isOn: Binding(get: { mail.settings.ask }, set: { mail.setAsk($0) })).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            if mail.isOn {
                line("arrow.clockwise", mail.busy ? "pulling…" : "pulled " + mail.lastPulled) {
                    Quiet(label: "pull now", tint: Theme.ink) { mail.pull() }
                }
            }
            if let said = mail.said {
                Label(said, systemImage: "info.circle").font(Theme.small).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Tasks handed over by email: "todo: …" as the subject, from you or these (an assistant you text).
    @ViewBuilder private var handOff: some View {
        line("arrow.down.message", "“todo: …” from", hint: "you, and those added here") {
            PlainField(text: $trustText, placeholder: "address", font: Theme.nsFont(14), onSubmit: {
                mail.trust(trustText, true)
                trustText = ""
            })
            .frame(width: 170, height: 18)
        }
        if let trusted = mail.settings.trusted, !trusted.isEmpty {
            FlowRow(trusted) { address in
                HStack(spacing: 3) {
                    Text(address)
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint)
                }
                .font(Theme.font(13))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Theme.field))
                .onTapGesture { mail.trust(address, false) }
            }
            .padding(.leading, 30)
        }
    }

    @ViewBuilder private var gmail: some View {
        let hint = GoogleAuth.client == nil ? "set up google calendar first"
            : mail.settings.gmail && !mail.gmailAllowed ? "connect google again to allow it" : "uses your google sign-in"
        line("envelope", "gmail", hint: hint) {
            if mail.settings.gmail, !mail.gmailAllowed, GoogleAuth.client != nil {
                Quiet(label: "connect", tint: Theme.ink) { calendar.connect() }
            }
            Toggle("", isOn: Binding(get: { mail.settings.gmail }, set: { mail.setGmail($0) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .disabled(GoogleAuth.client == nil)
        }
    }

    @ViewBuilder private var outlook: some View {
        switch mail.outlook {
        case .setUp:
            line("envelope.badge", "outlook", hint: "needs an app of your own, once") { EmptyView() }
            VStack(alignment: .leading, spacing: 8) {
                line("plus.app", "entra › app registrations › new") { open("https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade") }
                line("laptopcomputer", "mobile and desktop: http://localhost") { EmptyView() }
                line("lock.open", "api permissions: mail.read") { EmptyView() }
                line("doc.on.clipboard", "paste its client id") { EmptyView() }
                HStack(spacing: 10) {
                    PlainField(text: $clientText, placeholder: "client id", font: Theme.nsFont(14), onSubmit: save)
                        .frame(height: 18)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
                    Quiet(label: "save", symbol: "key", tint: Theme.ink, action: save)
                }
                if bad { Text("that isn't a client id").font(Theme.small).foregroundStyle(Theme.secondary) }
            }
            .padding(.leading, 28)
        case .signedOut:
            line("envelope.badge", "outlook", hint: "signs in in your browser") {
                Quiet(label: "connect", tint: Theme.ink) { mail.connectOutlook() }
                Quiet(label: "forget app") { Secrets.delete("outlook-client"); mail.disconnectOutlook() }
            }
        case .signingIn:
            line("hourglass", "outlook: finish in your browser") { EmptyView() }
        case .connected:
            line("envelope.badge", "outlook", hint: "connected") {
                Quiet(label: "disconnect") { mail.disconnectOutlook() }
                Toggle("", isOn: Binding(get: { mail.settings.outlook }, set: { mail.setOutlook($0) }))
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
        }
    }

    private func save() {
        bad = !mail.saveOutlookClient(clientText.trimmingCharacters(in: .whitespacesAndNewlines))
        if !bad { clientText = ""; mail.connectOutlook() }
    }

    private func open(_ link: String) -> some View {
        Quiet(label: "open", symbol: "arrow.up.right") { if let url = URL(string: link) { NSWorkspace.shared.open(url) } }
    }

    private func line<Trailing: View>(_ icon: String, _ words: String, hint: String? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(words).font(Theme.font(15))
                if let hint { Text(hint).font(Theme.font(12.5)).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// Canvas: assignments as tasks, due when Canvas says, in the course's list.
struct CanvasSection: View {
    @ObservedObject var canvas: CanvasBridge
    @Local private var text = ""
    @Local private var site = ""
    @Local private var bad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text("canvas").font(Theme.font(19, bold: true)) } icon: { Image(systemName: "graduationcap").foregroundStyle(Theme.accent) }
            line("checklist", "assignments as tasks", hint: "due when canvas says, in the course's list") {
                Toggle("", isOn: Binding(get: { canvas.settings.on }, set: { canvas.setOn($0) })).toggleStyle(.switch).controlSize(.small).labelsHidden()
                    .disabled(!canvas.connected)
            }
            line("checkmark.circle", "submitted there, done here", hint: "moved there, moved here") { EmptyView() }
            line("building.columns", canvas.settings.site.replacingOccurrences(of: "https://", with: "")) {
                PlainField(text: $site, placeholder: "another school", font: Theme.nsFont(13.5), onSubmit: { canvas.setSite(site); site = "" })
                    .frame(width: 150, height: 17)
            }
            if canvas.connected {
                line("link", "connected " + canvas.how) { Quiet(label: "forget") { canvas.forget() } }
                line("arrow.clockwise", canvas.busy ? "pulling…" : "pulled " + canvas.lastPulled) {
                    Quiet(label: "pull now", tint: Theme.ink) { canvas.pull() }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    line("person.crop.circle", "canvas › account › settings") { open(canvas.settings.site + "/profile/settings") }
                    line("key", "new access token, then paste it") { EmptyView() }
                    line("calendar", "or: calendar › calendar feed address") { EmptyView() }
                    HStack(spacing: 10) {
                        PlainField(text: $text, placeholder: "token or feed", font: Theme.nsFont(14), onSubmit: save)
                            .frame(height: 18)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
                        Quiet(label: "connect", symbol: "link", tint: Theme.ink, action: save)
                    }
                    if bad { Text("that doesn't look like either").font(Theme.small).foregroundStyle(Theme.secondary) }
                }
                .padding(.leading, 28)
            }
            if let said = canvas.said {
                Label(said, systemImage: "info.circle").font(Theme.small).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save() {
        bad = !canvas.connect(text)
        if !bad { text = "" }
    }

    private func open(_ link: String) -> some View {
        Quiet(label: "open", symbol: "arrow.up.right") { if let url = URL(string: link) { NSWorkspace.shared.open(url) } }
    }

    private func line<Trailing: View>(_ icon: String, _ words: String, hint: String? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(words).font(Theme.font(15))
                if let hint { Text(hint).font(Theme.font(12.5)).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// toyl on your iPhone: on or off, pairing a phone (a code to scan, or six digits), and the phones
/// that are paired.
struct PhoneSection: View {
    @ObservedObject var phone: PhoneLink

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text("iphone").font(Theme.font(19, bold: true)) } icon: { Image(systemName: "iphone").foregroundStyle(Theme.accent) }
            line("plus.circle", "add tasks and run timers from your phone", hint: phone.overTailscale ? "anywhere, through tailscale" : "on the same wi-fi as this mac") {
                Toggle("", isOn: Binding(get: { phone.isOn }, set: { phone.setOn($0) })).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            if phone.isOn {
                if let pairing = phone.pairing {
                    if let paired = pairing.paired {
                        line("checkmark.circle", "\(paired) paired") { EmptyView() }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            if let picture = phone.pairingPicture {
                                Image(decorative: picture, scale: 1)
                                    .interpolation(.none)
                                    .resizable()
                                    .renderingMode(.template)
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 132, height: 132)
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                line("camera", "scan with the camera") { EmptyView() }
                                line("number", "or type " + spaced(pairing.code)) { EmptyView() }
                                line("square.and.arrow.up", "then share › add to home screen") { EmptyView() }
                                Quiet(label: "stop", tint: Theme.secondary) { phone.stopPairing() }
                            }
                        }
                        .padding(.leading, 28)
                    }
                } else {
                    line("qrcode", "pair a phone") { Quiet(label: "pair", tint: Theme.ink) { phone.pair() } }
                }
                line("link", phone.address.replacingOccurrences(of: "http://", with: "")) { EmptyView() }
                if !phone.devices.isEmpty {
                    line("iphone", phone.devices.count == 1 ? "1 phone paired" : "\(phone.devices.count) phones paired") {
                        Quiet(label: "forget") { phone.forget() }
                    }
                }
                if case .failed(let why) = phone.status {
                    Label(why.lowercased(), systemImage: "exclamationmark.circle").font(Theme.small).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private func spaced(_ code: String) -> String { String(code.prefix(3)) + " " + String(code.suffix(3)) }

    private func line<Trailing: View>(_ icon: String, _ words: String, hint: String? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(words).font(Theme.font(15)).textSelection(.enabled)
                if let hint { Text(hint).font(Theme.font(12.5)).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

import ServiceManagement

/// The panel ⌘⌥X brings up over any app: type a task, Return, and it's in (and you're back
/// where you were).
final class QuickEntryPanel: NSPanel {
    init(model: AppModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 600, height: 118),
                   styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        backgroundColor = Theme.nsPaper
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(button)?.isHidden = true }
        baseHeight = frame.height
        contentView = NSHostingView(rootView: QuickEntryView(model: model, close: { [weak self] in self?.orderOut(nil) },
                                                             fit: { [weak self] extra in self?.fit(extra) }))
    }

    override var canBecomeKey: Bool { true }

    private var baseHeight: CGFloat = 0

    /// Taller by `extra` (or back to its height), its top staying where it is.
    func fit(_ extra: CGFloat) {
        let height = baseHeight + extra
        guard abs(frame.height - height) > 0.5 else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    /// Clicking anywhere else puts it away, as Spotlight goes.
    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    func show() {
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            setFrameOrigin(NSPoint(x: frame.midX - self.frame.width / 2, y: frame.maxY - frame.height * 0.28))
        }
        makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .toylQuickEntry, object: nil)
    }
}

extension Notification.Name {
    static let toylQuickEntry = Notification.Name("toyl.quickEntry")
}

struct QuickEntryView: View {
    @ObservedObject var model: AppModel
    let close: () -> Void
    /// How much taller than usual it needs to be (its slash menu showing), for the panel.
    var fit: (CGFloat) -> Void = { _ in }
    @Local private var text = ""
    @Local private var focus = 0
    @Local private var added: String?
    @Local private var slash = SlashPick()

    var body: some View {
        let menu = slash.menu(text)
        let parsed = text.isEmpty || menu != nil ? nil : Quick.parse(text, lists: model.snap.lists, weekStart: model.snap.weekStart)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(added ?? "add to toyl", systemImage: added == nil ? "plus" : "checkmark")
                    .font(Theme.font(13.5)).foregroundStyle(added == nil ? Theme.faint : Theme.accent)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: added)
                Spacer()
                HStack(spacing: 12) {
                    Label("add", systemImage: "return")
                    Label("another", systemImage: "command")
                    Label("close", systemImage: "escape")
                }
                .font(Theme.font(12.5))
                .foregroundStyle(Theme.faint)
                Quiet(label: "", symbol: "xmark", size: 12, action: close).help("close (esc)")
            }
            PlainField(text: $text, placeholder: "new task", font: Theme.nsFont(22), autofocus: true, focus: focus,
                       onSubmit: { if !slash.take(in: &text) { add(keepOpen: false) } },
                       onCommandSubmit: { if !slash.take(in: &text) { add(keepOpen: true) } },
                       onEscape: { if !slash.close(text) { close() } },
                       onTab: { _ = slash.take(in: &text); return true },
                       onUp: { slash.move(-1, in: text) },
                       onDown: { slash.move(1, in: text) },
                       onLines: { pasted in
                           guard let note = Quick.note(pasted) else { text = Quick.oneLine(pasted); return }
                           model.add(note, byPlace: false)
                           added = model.banner
                       },
                       marks: parsed.map { Quick.marks(in: text, read: $0) } ?? [])
                .frame(height: 28)
            // "/": the words it could be, in a menu under the field (the panel grows to hold it).
            if let menu {
                SlashMenu(words: menu.words, picked: slash.picked(in: menu.words.count), pick: { slash.index = $0 }) { choice in
                    _ = slash.take(choice, in: &text)
                    focus += 1
                }
            }
            HStack(spacing: 6) {
                if let command = Quick.command(text, lists: model.snap.lists, weekStart: model.snap.weekStart) {
                    Chip(text: "↩ " + model.describe(command), tint: Theme.accent, filled: true)
                } else if menu != nil {
                    Text("↑ ↓ to pick · return or tab to take it · esc to put it away").font(Theme.font(12.5)).foregroundStyle(Theme.faint)
                } else if let parsed {
                    ForEach(parsed.tokens(lists: model.snap.lists), id: \.self) { Chip(text: $0.text, filled: true) }
                    if parsed.listId == nil, parsed.newList == nil, !parsed.idea, let guess = model.suggestion(for: parsed.title) {
                        Chip(text: "→ " + model.display(guess.list.displayName))
                    }
                } else {
                    Text("?  idea    #  list or tag    by fri  due    ~30m  length    /timer    !  pin").font(Theme.font(12.5)).foregroundStyle(Theme.faint)
                }
                Spacer()
            }
            .frame(height: 20)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: .toylQuickEntry)) { _ in
            added = nil
            focus += 1
        }
        .onChange(of: menu?.words.count ?? 0) { _, count in fit(count == 0 ? 0 : SlashMenu.height(count) + 10) }
        .onChange(of: text) { _, now in slash.typed(now) }
        .onAppear { slash.weekStart = model.snap.weekStart }
    }

    private func add(keepOpen: Bool) {
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return close() }
        // "/list groceries" and the rest: that, not a task. One that needs the window (a name to
        // type, the calendar's form) brings it forward.
        if let command = Quick.command(typed, lists: model.snap.lists, weekStart: model.snap.weekStart) {
            text = ""
            let wantsWindow = model.perform(command)
            if wantsWindow {
                close()
                (NSApp.delegate as? AppDelegate)?.showMain()
            } else if keepOpen {
                added = model.describe(command)
            } else {
                close()
            }
            return
        }
        var draft = Quick.parse(typed, lists: model.snap.lists, weekStart: model.snap.weekStart).draft(source: "quick entry")
        if draft.listId == nil, draft.newListName == nil, model.suggestWhileTyping, let guess = model.suggestion(for: draft.title) { draft.listId = guess.list.id }
        model.store.add(draft)
        text = ""
        if keepOpen { added = "added “\(draft.title)”" } else { close() }
    }
}
