import Carbon
import Foundation

enum HotKeyAction: UInt32, CaseIterable {
    case toggleNotchIsland = 1
    case toggleExpandNotch = 2
    case toggleNotchBottomLyrics = 3
    case toggleFloatingWindow = 4
    case toggleFloatingLock = 5
    case toggleMenuBarLyrics = 6
    case toggleTranslation = 7
    case offsetDecrease = 8
    case offsetIncrease = 9
    case toggleFullLyricsWindow = 10

    var title: String {
        switch self {
        case .toggleNotchIsland: return "显示/隐藏灵动岛"
        case .toggleExpandNotch: return "展开/收起灵动岛"
        case .toggleNotchBottomLyrics: return "显示/隐藏灵动岛底部歌词"
        case .toggleFloatingWindow: return "显示/隐藏悬浮歌词窗"
        case .toggleFloatingLock: return "锁定/解锁悬浮歌词窗"
        case .toggleMenuBarLyrics: return "显示/隐藏菜单栏歌词"
        case .toggleTranslation: return "开启/关闭歌词翻译"
        case .offsetDecrease: return "歌词延后 0.5 秒"
        case .offsetIncrease: return "歌词提前 0.5 秒"
        case .toggleFullLyricsWindow: return "打开/关闭大窗歌词"
        }
    }

    var shortcutDisplay: String {
        switch self {
        case .toggleNotchIsland: return "⌥⌘D"
        case .toggleExpandNotch: return "⌥⌘E"
        case .toggleNotchBottomLyrics: return "⌥⌘B"
        case .toggleFloatingWindow: return "⌥⌘F"
        case .toggleFloatingLock: return "⌥⌘L"
        case .toggleMenuBarLyrics: return "⌥⌘M"
        case .toggleTranslation: return "⌥⌘T"
        case .offsetDecrease: return "⌥⌘["
        case .offsetIncrease: return "⌥⌘]"
        case .toggleFullLyricsWindow: return "⌥⌘K"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .toggleNotchIsland: return UInt32(kVK_ANSI_D)
        case .toggleExpandNotch: return UInt32(kVK_ANSI_E)
        case .toggleNotchBottomLyrics: return UInt32(kVK_ANSI_B)
        case .toggleFloatingWindow: return UInt32(kVK_ANSI_F)
        case .toggleFloatingLock: return UInt32(kVK_ANSI_L)
        case .toggleMenuBarLyrics: return UInt32(kVK_ANSI_M)
        case .toggleTranslation: return UInt32(kVK_ANSI_T)
        case .offsetDecrease: return UInt32(kVK_ANSI_LeftBracket)
        case .offsetIncrease: return UInt32(kVK_ANSI_RightBracket)
        case .toggleFullLyricsWindow: return UInt32(kVK_ANSI_K)
        }
    }

    var modifiers: UInt32 {
        UInt32(cmdKey | optionKey)
    }
}

final class HotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private let handler: (HotKeyAction) -> Void

    private static let signature: OSType = 0x4D454C4F // 'MELO'

    init(handler: @escaping (HotKeyAction) -> Void) {
        self.handler = handler
    }

    deinit {
        unregisterAll()
    }

    func registerAll() {
        unregisterAll()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                    return noErr
                }
                if let action = HotKeyAction(rawValue: hotKeyID.id) {
                    let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async {
                        manager.handler(action)
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )

        for action in HotKeyAction.allCases {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            let status = RegisterEventHotKey(
                action.keyCode,
                action.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr {
                hotKeyRefs.append(ref)
            }
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }
        hotKeyRefs.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
