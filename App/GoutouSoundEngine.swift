import AudioToolbox
import AVFoundation
import Foundation

/// 系统按键音 + 6 套高保真机械键盘按键音效包（App 内可实时试听，键盘端同步偏好）。
enum GoutouSoundPack: String, Codable, CaseIterable, Identifiable {
    case off
    case system
    case mahjong
    case blueClick = "blue_click"
    case brownTact = "brown_tact"
    case waterDrop = "water_drop"
    case typewriter
    case woodfish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "静音模式"
        case .system: return "系统按键音"
        case .mahjong: return "麻将石子音"
        case .blueClick: return "清脆青轴"
        case .brownTact: return "温润茶轴"
        case .waterDrop: return "林间水滴"
        case .typewriter: return "复古打字机"
        case .woodfish: return "禅意木鱼"
        }
    }

    var subtitle: String {
        switch self {
        case .off: return "仅保留线性马达触感震动"
        case .system: return "跟随 iOS 系统原生键盘清脆按键音"
        case .mahjong: return "厚实低频 Hi-Fi 客制化手感"
        case .blueClick: return "干脆利落段落感强"
        case .brownTact: return "柔和段落不刺耳，久打舒适"
        case .waterDrop: return "轻盈剔透，夜间安静悦耳"
        case .typewriter: return "机械金属敲击节奏感"
        case .woodfish: return "清心减压，聊天不内耗"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "speaker.slash.fill"
        case .system: return "speaker.wave.2.fill"
        case .mahjong: return "square.grid.2x2.fill"
        case .blueClick: return "bolt.fill"
        case .brownTact: return "leaf.fill"
        case .waterDrop: return "drop.fill"
        case .typewriter: return "keyboard.fill"
        case .woodfish: return "bell.fill"
        }
    }
}

final class GoutouSoundEngine {
    static let shared = GoutouSoundEngine()

    private var players: [String: AVAudioPlayer] = [:]
    private var keyCycle = 0

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
    }

    func playPreview(pack: GoutouSoundPack, kind: String = "key") {
        guard pack != .off else { return }
        if pack == .system {
            AudioServicesPlaySystemSound(1104)
            return
        }
        let variant: String
        if kind == "key" {
            keyCycle = (keyCycle + 1) % 3
            variant = "key\(keyCycle + 1)"
        } else {
            variant = kind
        }
        let resource = "sound_\(pack.rawValue)_\(variant)"
        if let cached = players[resource] {
            cached.currentTime = 0
            cached.play()
            return
        }
        let url = Bundle.main.url(forResource: resource, withExtension: "wav")
            ?? Bundle.main.url(forResource: resource, withExtension: "wav", subdirectory: "Sounds")
        guard let fileURL = url, let player = try? AVAudioPlayer(contentsOf: fileURL) else { return }
        player.volume = 0.65
        player.prepareToPlay()
        players[resource] = player
        player.play()
    }
}
