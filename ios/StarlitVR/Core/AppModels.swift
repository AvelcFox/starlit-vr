import Foundation
import SwiftUI

enum VRMode: String, CaseIterable, Identifiable {
    case cinema = "cinema"
    case trinus = "trinus"
    var id: String { rawValue }
    var title: String { self == .cinema ? "Кинозал" : "Trinus VR" }
}

enum VREnvironment: String, CaseIterable, Identifiable {
    case cabin = "cabin"
    case starlit = "starlit"
    case rainyLoft = "loft"
    case rooftop = "rooftop"
    case campfire = "campfire"
    case oledVoid = "void"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cabin: return "Кабина"
        case .starlit: return "Космос"
        case .rainyLoft: return "Лофт"
        case .rooftop: return "Крыша"
        case .campfire: return "Костёр"
        case .oledVoid: return "OLED"
        }
    }
}

enum MediaSource: String, CaseIterable, Identifiable {
    case demo = "demo"
    case pc = "pc"
    case video = "video"
    case browser = "browser"
    var id: String { rawValue }
}

enum TrinusLayout: String, CaseIterable, Identifiable {
    case monoDup = "mono-dup"
    case sbs = "sbs"
    var id: String { rawValue }
    var title: String { self == .monoDup ? "2D в оба глаза" : "SBS 3D" }
}

@MainActor
final class VRAppState: ObservableObject {
    @AppStorage("pc_host") var pcHost: String = "192.168.31.208"
    @AppStorage("pc_port") var pcPort: Int = 8080
    @AppStorage("last_browser_url") var browserURL: String = "https://www.youtube.com"

    @Published var showSplash: Bool = true
    @Published var mode: VRMode = .cinema
    @Published var stereo: Bool = false
    @Published var environment: VREnvironment = .cabin
    @Published var source: MediaSource = .demo
    @Published var trinusLayout: TrinusLayout = .monoDup

    @Published var showControls: Bool = false
    @Published var hideAllUI: Bool = false
    @Published var showBrowserOverlay: Bool = false

    @Published var mouseLookEnabled: Bool = false
    @Published var sensitivity: Double = 11.0
    @Published var invertY: Bool = false

    @Published var screenSize: Double = 1.0
    @Published var screenDistance: Double = 5.0
    @Published var screenCurve: Double = 0.30
    @Published var roomLight: Double = 0.85

    @Published var fov: Double = 78.0
    @Published var ipdMm: Double = 64.0
    @Published var trinusZoom: Double = 1.0

    @Published var localVideoURL: URL? = nil
    @Published var streamURLText: String = ""
    @Published var isPlaying: Bool = true
    @Published var gamepadName: String? = nil
}
