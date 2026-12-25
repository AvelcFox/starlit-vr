import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var state: VRAppState
    @StateObject private var tracker = MotionTracker()
    @StateObject private var stream = StreamClient()
    @StateObject private var gamepad = GamepadManager()
    @StateObject private var browser = BrowserScreenHost()

    @State private var player: AVPlayer? = nil
    @State private var showFileImporter = false
    @State private var urlDraft: String = "https://www.youtube.com"

    var body: some View {
        ZStack {
            StereoVRView(tracker: tracker, stream: stream, browser: browser, player: player)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard !state.showSplash else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        state.hideAllUI.toggle()
                        if state.hideAllUI { state.showControls = false }
                    }
                }

            // Hidden WKWebView mounted offscreen when in VR browser mode so snapshots keep running smoothly
            if state.source == .browser && !state.showBrowserOverlay {
                InteractiveBrowserRepresentable(webView: browser.webView)
                    .frame(width: 1280, height: 720)
                    .opacity(0.001)
                    .allowsHitTesting(false)
            }

            // Interactive 2D Browser Overlay (for clicking, logging in, searching)
            if state.showBrowserOverlay && !state.showSplash && !state.hideAllUI {
                browserOverlay
            }

            // Top bar (completely removed when hideAllUI == true)
            if !state.showSplash && !state.hideAllUI {
                topBar
            }

            if state.showControls && !state.showSplash && !state.hideAllUI {
                controlsDrawer
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            if state.showSplash {
                splashOverlay
            }
        }
        .ignoresSafeArea()
        .onAppear {
            urlDraft = state.browserURL
            tracker.start()
            tracker.onEulerSample = { [weak stream, weak state] yaw, pitch, roll in
                guard let stream = stream, let state = state else { return }
                stream.sendOrientation(
                    yaw: yaw,
                    pitch: pitch,
                    roll: roll,
                    trinus: state.mode == .trinus
                )
            }
            wireGamepad()
            gamepad.start()
            stream.connectControl(host: state.pcHost, port: state.pcPort)
        }
        .onDisappear {
            gamepad.stop()
            browser.stopSnapshotLoop()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .video],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                _ = url.startAccessingSecurityScopedResource()
                state.localVideoURL = url
                let av = AVPlayer(url: url)
                player = av
                av.play()
                state.source = .video
                state.isPlaying = true
                state.showBrowserOverlay = false
                browser.stopSnapshotLoop()
                stream.disconnectStream()
            }
        }
    }

    // MARK: - Gamepad Mapping
    private func wireGamepad() {
        gamepad.onPlayPause = {
            if state.source == .video, let p = player {
                if state.isPlaying { p.pause() } else { p.play() }
                state.isPlaying.toggle()
            } else if state.source == .browser {
                state.showBrowserOverlay.toggle()
            }
        }
        gamepad.onToggleMenu = {
            withAnimation(.easeInOut(duration: 0.2)) {
                if state.stereo {
                    state.stereo = false
                    state.hideAllUI = false
                    state.showControls = true
                } else {
                    state.hideAllUI = false
                    state.showControls.toggle()
                }
            }
        }
        gamepad.onToggleHideUI = {
            withAnimation(.easeInOut(duration: 0.2)) {
                state.hideAllUI.toggle()
                if state.hideAllUI { state.showControls = false }
            }
        }
        gamepad.onCycleEnv = {
            let all = VREnvironment.allCases
            if let idx = all.firstIndex(of: state.environment) {
                state.environment = all[(idx + 1) % all.count]
            }
        }
        gamepad.onToggleTrinus = {
            switchMode(state.mode == .cinema ? .trinus : .cinema)
        }
        gamepad.onToggleStereo = {
            withAnimation(.easeInOut(duration: 0.2)) {
                state.stereo.toggle()
                if state.stereo {
                    state.showControls = false
                    state.hideAllUI = true
                } else {
                    state.hideAllUI = false
                }
            }
        }
        gamepad.onRecenter = {
            tracker.recenter()
            stream.sendControl(["t": "recenter"])
        }
        gamepad.onSeekDelta = { delta in
            if state.source == .video, let p = player {
                let target = CMTimeGetSeconds(p.currentTime()) + delta
                p.seek(to: CMTime(seconds: max(0, target), preferredTimescale: 600))
            } else if state.source == .browser {
                if delta < 0 { browser.goBack() } else { browser.goForward() }
            }
        }
        gamepad.onSizeDelta = { delta in
            state.screenSize = max(0.6, min(1.6, state.screenSize + delta))
        }
        gamepad.onLookAxis = { x, y in
            tracker.applyDrag(dx: x * 8.5, dy: -y * 6.5)
        }
    }

    // MARK: - Top Floating Pill Bar
    private var topBar: some View {
        VStack {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    modeChip("Кинозал", icon: "sparkles.tv", active: state.mode == .cinema) {
                        switchMode(.cinema)
                    }
                    modeChip("Trinus VR", icon: "visionpro", active: state.mode == .trinus) {
                        switchMode(.trinus)
                    }
                    modeChip("VR SBS", icon: "eyeglasses", active: state.stereo) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            state.stereo.toggle()
                            if state.stereo {
                                state.showControls = false
                                state.hideAllUI = true
                            }
                        }
                    }
                }
                .padding(4)
                .background(.ultraThinMaterial, in: Capsule())

                Spacer()

                HStack(spacing: 8) {
                    if let gp = gamepad.connectedName {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.green)
                            .help(gp)
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                    }

                    Text(statusText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            state.hideAllUI = true
                            state.showControls = false
                        }
                    } label: {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                    }

                    Button {
                        tracker.recenter()
                        stream.sendControl(["t": "recenter"])
                    } label: {
                        Image(systemName: "scope")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                    }

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            state.showControls.toggle()
                        }
                    } label: {
                        Image(systemName: state.showControls ? "xmark" : "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            Spacer()
        }
    }

    private var statusText: String {
        if state.mode == .trinus || state.source == .pc {
            let rtt = stream.rttMs.map { "\($0)ms" } ?? "--"
            let m = state.mouseLookEnabled ? " · 🖱" : ""
            return "\(stream.fps) FPS · \(rtt)\(m)"
        }
        return state.environment.title.uppercased()
    }

    private func modeChip(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(active ? .white : .white.opacity(0.68))
            .background(active ? Color.purple.opacity(0.55) : Color.clear, in: Capsule())
        }
    }

    // MARK: - Interactive Browser Overlay
    private var browserOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { browser.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.1), in: Circle())
                }
                Button { browser.goForward() } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.1), in: Circle())
                }
                Button { browser.reload() } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.1), in: Circle())
                }

                TextField("URL или поиск…", text: $urlDraft)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        state.browserURL = urlDraft
                        browser.load(urlDraft)
                    }

                Button("Открыть") {
                    state.browserURL = urlDraft
                    browser.load(urlDraft)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)

                Button {
                    state.showBrowserOverlay = false
                    browser.startSnapshotLoop()
                } label: {
                    Label("На 3D-экран", systemImage: "tv")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            }
            .padding(10)
            .background(.ultraThinMaterial)

            InteractiveBrowserRepresentable(webView: browser.webView)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
        }
        .padding(.top, 54)
        .background(Color.black.opacity(0.62))
    }

    // MARK: - Splash Screen
    private var splashOverlay: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.05, blue: 0.11).opacity(0.92),
                    Color(red: 0.09, green: 0.06, blue: 0.20).opacity(0.90),
                    Color(red: 0.03, green: 0.10, blue: 0.16).opacity(0.92),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(LinearGradient(colors: [.purple, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 44, height: 44)
                        Image(systemName: "sparkles")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("StarlitVR Native")
                            .font(.system(size: 24, weight: .bold))
                        Text("Metal · SceneKit · CoreMotion 120Hz · Геймпад · Браузер")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }

                HStack(spacing: 10) {
                    TextField("IP компьютера (напр. 192.168.31.208)", text: $state.pcHost)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(maxWidth: 260)
                    Button("Подключить") {
                        stream.connectControl(host: state.pcHost, port: state.pcPort)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                }

                HStack(spacing: 12) {
                    splashButton("Кинозал 2D", sub: "Свободный обзор", icon: "sparkles.tv", tint: .purple) {
                        state.showSplash = false
                        switchMode(.cinema)
                        state.stereo = false
                    }
                    splashButton("Кинозал VR", sub: "Стерео SBS", icon: "eyeglasses", tint: .cyan) {
                        state.showSplash = false
                        switchMode(.cinema)
                        state.stereo = true
                        state.hideAllUI = true
                    }
                    splashButton("Trinus VR", sub: "Прямой ПК-стрим", icon: "visionpro", tint: .orange) {
                        state.showSplash = false
                        switchMode(.trinus)
                        state.stereo = true
                        state.hideAllUI = true
                    }
                }

                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(stream.connected ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(stream.connected ? "ПК подключён (\(state.pcHost))" : "Ожидание подключения к ПК")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    if let gp = gamepad.connectedName {
                        Text("🎮 \(gp)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.green)
                    }
                }
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.14)))
            .padding(20)
        }
    }

    private func splashButton(_ title: String, sub: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .frame(width: 148, height: 92)
            .background(tint.opacity(0.24), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(tint.opacity(0.55)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Settings Drawer
    private var controlsDrawer: some View {
        HStack {
            Spacer()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Источник")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        pill("Lounge", active: state.source == .demo) {
                            state.source = .demo
                            state.showBrowserOverlay = false
                            browser.stopSnapshotLoop()
                            stream.disconnectStream()
                        }
                        pill("ПК стрим", active: state.source == .pc) {
                            state.source = .pc
                            state.showBrowserOverlay = false
                            browser.stopSnapshotLoop()
                            stream.connectStream(host: state.pcHost, port: state.pcPort)
                        }
                        pill("Видео iPhone", active: state.source == .video) {
                            showFileImporter = true
                        }
                        pill("Браузер", active: state.source == .browser) {
                            state.source = .browser
                            stream.disconnectStream()
                            if browser.webView.url == nil {
                                browser.load(state.browserURL)
                            }
                            browser.startSnapshotLoop()
                            state.showBrowserOverlay = true
                            state.showControls = false
                        }
                    }

                    if state.source == .browser {
                        HStack(spacing: 6) {
                            pill("YouTube", active: false) {
                                urlDraft = "https://www.youtube.com"
                                state.browserURL = urlDraft
                                browser.load(urlDraft)
                                state.showBrowserOverlay = true
                            }
                            pill("Twitch", active: false) {
                                urlDraft = "https://www.twitch.tv"
                                state.browserURL = urlDraft
                                browser.load(urlDraft)
                                state.showBrowserOverlay = true
                            }
                            pill("Открыть UI", active: state.showBrowserOverlay) {
                                state.showBrowserOverlay.toggle()
                                state.showControls = false
                            }
                        }
                    }

                    if state.source == .video {
                        Button(state.isPlaying ? "⏸ Пауза" : "▶ Воспроизвести") {
                            if state.isPlaying { player?.pause() } else { player?.play() }
                            state.isPlaying.toggle()
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Divider()

                    Text("Место отдыха")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(VREnvironment.allCases) { env in
                            pill(env.title, active: state.environment == env) {
                                state.environment = env
                            }
                        }
                    }

                    labeledSlider("Свет в комнате", value: $state.roomLight, range: 0...1)
                    labeledSlider("Размер экрана", value: $state.screenSize, range: 0.6...1.6)
                    labeledSlider("Дистанция", value: $state.screenDistance, range: 3.0...8.0)
                    labeledSlider("Изгиб IMAX", value: $state.screenCurve, range: 0.05...0.65)

                    Divider()

                    Text("Trinus VR")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Picker("Раскладка", selection: $state.trinusLayout) {
                        ForEach(TrinusLayout.allCases) { l in
                            Text(l.title).tag(l)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Head-Track → мышь ПК", isOn: $state.mouseLookEnabled)
                        .onChange(of: state.mouseLookEnabled) { enabled in
                            stream.sendControl(["t": "mouse_toggle", "enabled": enabled])
                        }
                    Toggle("Инвертировать Y", isOn: $state.invertY)
                        .onChange(of: state.invertY) { inv in
                            stream.sendControl(["t": "set_config", "invert_y": inv])
                        }
                    labeledSlider("Чувствительность", value: $state.sensitivity, range: 2...28)
                        .onChange(of: state.sensitivity) { s in
                            stream.sendControl(["t": "set_config", "sensitivity": s])
                        }
                    labeledSlider("Зум Trinus", value: $state.trinusZoom, range: 0.75...1.3)

                    Divider()

                    Text("Оптика")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    labeledSlider("IPD (мм)", value: $state.ipdMm, range: 52...76)
                    labeledSlider("FOV (°)", value: $state.fov, range: 58...105)

                    Text("Двойной тап по экрану — полностью скрыть/показать UI.\nГеймпад: A — пауза/браузер, B — меню, X — сцена, Y — Trinus, L1 — VR SBS, R1 — центр, Menu — скрыть UI.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .frame(width: 315)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.14)))
            .padding(.top, 56)
            .padding(.trailing, 14)
            .padding(.bottom, 14)
        }
    }

    private func pill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? Color.purple.opacity(0.55) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.cyan)
            }
            Slider(value: value, in: range)
                .tint(.purple)
        }
    }

    private func switchMode(_ mode: VRMode) {
        state.mode = mode
        if mode == .trinus {
            state.source = .pc
            state.showBrowserOverlay = false
            browser.stopSnapshotLoop()
            stream.connectControl(host: state.pcHost, port: state.pcPort)
            stream.connectStream(host: state.pcHost, port: state.pcPort)
        } else if state.mouseLookEnabled {
            state.mouseLookEnabled = false
            stream.sendControl(["t": "mouse_toggle", "enabled": false])
        }
    }
}
