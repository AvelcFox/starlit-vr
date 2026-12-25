import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var state: VRAppState
    @StateObject private var tracker = MotionTracker()
    @StateObject private var stream = StreamClient()

    @State private var player: AVPlayer? = nil
    @State private var showFileImporter = false

    var body: some View {
        ZStack {
            StereoVRView(tracker: tracker, stream: stream, player: player)
                .ignoresSafeArea()
                .onTapGesture {
                    if !state.showSplash && state.stereo {
                        state.stereo = false
                        state.showControls = true
                    }
                }

            if !state.showSplash {
                topBar
                    .opacity(state.stereo ? 0.14 : 1.0)
            }

            if state.showControls && !state.showSplash {
                controlsDrawer
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            if state.showSplash {
                splashOverlay
            }
        }
        .ignoresSafeArea()
        .onAppear {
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
            stream.connectControl(host: state.pcHost, port: state.pcPort)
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
                stream.disconnectStream()
            }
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
                            if state.stereo { state.showControls = false }
                        }
                    }
                }
                .padding(4)
                .background(.ultraThinMaterial, in: Capsule())

                Spacer()

                HStack(spacing: 8) {
                    Text(statusText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())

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
                        Text("Metal · SceneKit · CoreMotion 120Hz · Trinus Bridge")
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
                    }
                    splashButton("Trinus VR", sub: "Прямой ПК-стрим", icon: "visionpro", tint: .orange) {
                        state.showSplash = false
                        switchMode(.trinus)
                        state.stereo = true
                    }
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(stream.connected ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(stream.connected ? "ПК подключён (\(state.pcHost))" : "Ожидание подключения к ПК")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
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
                    HStack(spacing: 8) {
                        pill("Lounge", active: state.source == .demo) {
                            state.source = .demo
                            stream.disconnectStream()
                        }
                        pill("ПК стрим", active: state.source == .pc) {
                            state.source = .pc
                            stream.connectStream(host: state.pcHost, port: state.pcPort)
                        }
                        pill("Видео iPhone", active: state.source == .video) {
                            showFileImporter = true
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
                    HStack(spacing: 8) {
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
                }
                .padding(16)
            }
            .frame(width: 310)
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
            stream.connectControl(host: state.pcHost, port: state.pcPort)
            stream.connectStream(host: state.pcHost, port: state.pcPort)
        } else if state.mouseLookEnabled {
            state.mouseLookEnabled = false
            stream.sendControl(["t": "mouse_toggle", "enabled": false])
        }
    }
}
