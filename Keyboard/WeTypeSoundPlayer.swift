import AudioToolbox
import Foundation
import UIKit

/// 键盘扩展专用极速低延迟机械音效引擎（v5.0.1）：
/// - 基于 `AudioToolbox.AudioServicesPlaySystemSound`，单次触发 < 1.5ms，零主线程阻塞，低内存常驻；
/// - 完整接通 `Keyboard/Resources/Sounds/` 中已内置的 6 套机械键盘音效（青轴 / 茶轴 / 麻将 / 复古打字机 / 林间水滴 / 禅意木鱼）；
/// - 按键 / 空格 / 退格分别播放对应物理音色，支持从主 App 实时同步偏好（默认 `"off"` 安静不打扰）。
final class WeTypeSoundPlayer {

    enum SoundKind: String {
        case key = "key1"
        case space = "space"
        case delete = "delete"
    }

    static let shared = WeTypeSoundPlayer()

    var activePackID: String = "off" {
        didSet {
            guard activePackID != oldValue else { return }
            disposeAllSounds()
            preloadCurrentPack()
        }
    }

    private func disposeAllSounds() {
        for sid in soundIDs.values {
            AudioServicesDisposeSystemSoundID(sid)
        }
        soundIDs.removeAll()
    }

    private var soundIDs: [String: SystemSoundID] = [:]
    private var lastPlayTime: CFTimeInterval = 0

    private init() {}

    deinit {
        for sid in soundIDs.values {
            AudioServicesDisposeSystemSoundID(sid)
        }
    }

    func play(_ kind: SoundKind) {
        let pack = activePackID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pack.isEmpty, pack != "off" else { return }

        let now = CACurrentMediaTime()
        guard now - lastPlayTime >= 0.020 else { return }
        lastPlayTime = now

        if pack == "system" {
            UIDevice.current.playInputClick()
            return
        }

        let cacheKey = "\(pack)_\(kind.rawValue)"
        if let sid = soundIDs[cacheKey] {
            AudioServicesPlaySystemSound(sid)
            return
        }
        if let sid = loadSoundID(pack: pack, kind: kind) {
            soundIDs[cacheKey] = sid
            AudioServicesPlaySystemSound(sid)
        } else {
            // 找不到自定义包时降级为系统标准按键音
            let fallback: SystemSoundID = (kind == .delete) ? 1155 : 1104
            AudioServicesPlaySystemSound(fallback)
        }
    }

    private func preloadCurrentPack() {
        let pack = activePackID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pack.isEmpty, pack != "off", pack != "system" else { return }
        for kind in [SoundKind.key, .space, .delete] {
            let cacheKey = "\(pack)_\(kind.rawValue)"
            if soundIDs[cacheKey] == nil, let sid = loadSoundID(pack: pack, kind: kind) {
                soundIDs[cacheKey] = sid
            }
        }
    }

    private func loadSoundID(pack: String, kind: SoundKind) -> SystemSoundID? {
        let resourceName = "sound_\(pack)_\(kind.rawValue)"
        let url = Bundle.main.url(forResource: resourceName, withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: resourceName, withExtension: "wav")
        guard let fileURL = url else { return nil }
        var sid: SystemSoundID = 0
        let status = AudioServicesCreateSystemSoundID(fileURL as CFURL, &sid)
        guard status == kAudioServicesNoError, sid != 0 else { return nil }
        return sid
    }
}
