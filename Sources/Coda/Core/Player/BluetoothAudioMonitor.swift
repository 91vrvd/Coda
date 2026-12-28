import AVFoundation
#if os(macOS)
import CoreAudio
#endif
import Foundation

/// Honest representation of how playback volume can be controlled for the active audio route.
public enum AudioVolumeControlCapability: Equatable, Sendable {
    /// OS exposes a live, writable system media volume slider (synced with hardware buttons & AVRCP).
    case systemControllable(routeLabel: String?)
    /// External hardware / fixed-volume output owns volume (e.g. USB DAC, HDMI, fixed CarPlay / car deck).
    /// Do NOT fake a writable slider or inject hidden software attenuation.
    case externalHardwareControlled(deviceName: String, reason: String)
}

/// Pure, unit-testable policy deciding whether an output route should show a live system volume
/// slider or an honest read-only external-hardware notice.
public enum BluetoothVolumeRoutingPolicy {
    public enum RoutePortKind: String, Equatable, Sendable {
        case builtInSpeaker
        case builtInReceiver
        case wiredHeadphones
        case bluetoothA2DP
        case bluetoothHFP
        case bluetoothLE
        case carAudio
        case airPlay
        case usbAudio
        case hdmi
        case other
    }

    public static func evaluate(
        ports: [RoutePortKind],
        deviceName: String,
        sliderIsEnabled: Bool,
        sliderIsHidden: Bool,
        sliderWidth: Double
    ) -> AudioVolumeControlCapability {
        let trimmedName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = trimmedName.isEmpty ? "外部音频设备" : trimmedName
        let isExternalFixedCandidate = ports.contains(.carAudio)
            || ports.contains(.hdmi)
            || ports.contains(.usbAudio)
            || ports.contains(.airPlay)
        let isBluetooth = ports.contains(.bluetoothA2DP)
            || ports.contains(.bluetoothHFP)
            || ports.contains(.bluetoothLE)

        let sliderWritable = sliderIsEnabled && !sliderIsHidden && sliderWidth > 1

        if !sliderWritable {
            let reason: String
            if ports.contains(.carAudio) || isBluetooth {
                reason = "当前车载/蓝牙设备独立控制硬件音量，请使用方向盘或车机旋钮调节"
            } else if ports.contains(.hdmi) {
                reason = "HDMI 输出由电视/功放直接控制音量"
            } else if ports.contains(.usbAudio) {
                reason = "当前外接音频设备锁定了系统音量，请使用设备旋钮调节"
            } else if isExternalFixedCandidate {
                reason = "当前输出设备由外部硬件直接控制音量"
            } else {
                reason = "系统当前不允许直接调节此输出设备音量"
            }
            return .externalHardwareControlled(deviceName: fallbackName, reason: reason)
        }

        if ports.contains(.carAudio) {
            return .systemControllable(routeLabel: "车载")
        } else if ports.contains(.bluetoothHFP) {
            return .systemControllable(routeLabel: "通话通道")
        } else if ports.contains(.bluetoothA2DP) || ports.contains(.bluetoothLE) {
            return .systemControllable(routeLabel: "蓝牙")
        } else if ports.contains(.airPlay) {
            return .systemControllable(routeLabel: "隔空播放")
        }
        return .systemControllable(routeLabel: nil)
    }

    public static func shouldRetryInterruptionRecovery(
        attempt: Int,
        maxAttempts: Int,
        isInterrupted: Bool,
        wasPlayingBeforeInterruption: Bool,
        hasVoiceMicRoute: Bool,
        otherAudioPlaying: Bool
    ) -> Bool {
        guard !isInterrupted, wasPlayingBeforeInterruption, attempt < maxAttempts else { return false }
        return hasVoiceMicRoute || otherAudioPlaying
    }
}

/// Monitors the active audio output route across iOS and macOS to detect
/// Bluetooth headphones, speakers, and car head units (A2DP / HFP / CarAudio),
/// powering Car Driving Mode auto-entry and Bluetooth AVRCP metadata refreshes.
@MainActor
final class BluetoothAudioMonitor: ObservableObject {
    static let shared = BluetoothAudioMonitor()

    @Published private(set) var isBluetoothConnected: Bool = false
    @Published private(set) var isCarAudioConnected: Bool = false
    @Published private(set) var outputDeviceName: String = ""
    @Published private(set) var activePortKinds: [BluetoothVolumeRoutingPolicy.RoutePortKind] = []
    /// Stable token representing the current Bluetooth/Car audio connection session.
    /// Does NOT change on minor route flickers for the same device, so exiting Driving Mode
    /// stays dismissed for the entire trip until the user actually disconnects and reconnects.
    @Published private(set) var currentConnectionSessionID: String? = nil

    var isRouteBluetoothOrCar: Bool { isBluetoothConnected || isCarAudioConnected }

    /// Effective classification (`.car` vs `.headphones`) of the currently connected Bluetooth output.
    var activeDeviceKind: BluetoothDeviceKind {
        SettingsManager.shared.classification(
            forBluetoothDevice: outputDeviceName,
            isCarAudioPort: isCarAudioConnected
        )
    }

    func shouldAutoTriggerDrivingMode(dismissedSessionKey: String?) -> Bool {
        let settings = SettingsManager.shared
        return BluetoothDeviceClassifier.shouldAutoEnterDrivingMode(
            enhancedFeaturesEnabled: settings.enhancedFeaturesEnabled,
            triggerMode: settings.bluetoothDrivingTriggerMode,
            isBluetoothOrCarConnected: isRouteBluetoothOrCar,
            deviceKind: activeDeviceKind,
            dismissedSessionKey: dismissedSessionKey,
            currentSessionKey: currentConnectionSessionID
        )
    }

    /// Fired whenever a Bluetooth or Car Audio output becomes active so the player
    /// can re-assert `AVAudioSession`, remote commands, and AVRCP Now Playing metadata.
    var onBluetoothRouteActivated: (() -> Void)?

    #if os(macOS)
    private var macListenerInstalled = false
    #endif
    private var activeDeviceSessionName: String = ""

    private init() {
        refreshRoute(notifyIfActivated: false)
        installObservers()
    }

    func refreshRoute(notifyIfActivated: Bool = true) {
        let wasBluetooth = isRouteBluetoothOrCar
        let previousName = outputDeviceName

        #if os(iOS)
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        var bt = false
        var car = false
        var name = ""
        var kinds: [BluetoothVolumeRoutingPolicy.RoutePortKind] = []
        for port in outputs {
            if name.isEmpty { name = port.portName }
            switch port.portType {
            case .carAudio:
                car = true
                name = port.portName
                kinds.append(.carAudio)
            case .bluetoothA2DP:
                bt = true
                name = port.portName
                kinds.append(.bluetoothA2DP)
            case .bluetoothHFP:
                bt = true
                name = port.portName
                kinds.append(.bluetoothHFP)
            case .bluetoothLE:
                bt = true
                name = port.portName
                kinds.append(.bluetoothLE)
            case .headphones, .headsetMic:
                kinds.append(.wiredHeadphones)
            case .airPlay:
                kinds.append(.airPlay)
            case .usbAudio:
                kinds.append(.usbAudio)
            case .HDMI:
                kinds.append(.hdmi)
            case .builtInSpeaker:
                kinds.append(.builtInSpeaker)
            case .builtInReceiver:
                kinds.append(.builtInReceiver)
            default:
                kinds.append(.other)
            }
        }
        isBluetoothConnected = bt
        isCarAudioConnected = car
        outputDeviceName = name
        activePortKinds = kinds
        #else
        let info = Self.detectMacOutputDevice()
        isBluetoothConnected = info.isBluetooth
        isCarAudioConnected = false
        outputDeviceName = info.name
        activePortKinds = info.isBluetooth ? [.bluetoothA2DP] : [.builtInSpeaker]
        #endif

        let isNowBluetooth = isRouteBluetoothOrCar
        if isNowBluetooth {
            let cleanName = outputDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanName.isEmpty {
                SettingsManager.shared.recordBluetoothDevice(cleanName, isCarAudioPort: isCarAudioConnected)
            }
            if !wasBluetooth || activeDeviceSessionName != cleanName || currentConnectionSessionID == nil {
                activeDeviceSessionName = cleanName
                currentConnectionSessionID = "\(cleanName)#\(UUID().uuidString.prefix(8))"
            }
        } else {
            activeDeviceSessionName = ""
            currentConnectionSessionID = nil
        }

        if notifyIfActivated && isNowBluetooth && (!wasBluetooth || previousName != outputDeviceName) {
            let kindLabel = activeDeviceKind.shortBadge
            RunLogStore.shared.log(
                category: .bluetooth,
                level: .info,
                message: "检测到蓝牙音频输出：\(outputDeviceName.isEmpty ? "蓝牙设备" : outputDeviceName)（\(kindLabel)）"
            )
            onBluetoothRouteActivated?()
        } else if notifyIfActivated && wasBluetooth && !isNowBluetooth {
            RunLogStore.shared.log(
                category: .bluetooth,
                level: .info,
                message: "蓝牙/车机音频已断开，当前输出：\(outputDeviceName.isEmpty ? "默认设备" : outputDeviceName)"
            )
        }
    }

    private func installObservers() {
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRoute(notifyIfActivated: true)
            }
        }
        #else
        guard !macListenerInstalled else { return }
        macListenerInstalled = true
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main
        ) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshRoute(notifyIfActivated: true)
            }
        }
        #endif
    }

    #if os(macOS)
    private static func detectMacOutputDevice() -> (isBluetooth: Bool, name: String) {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            return (false, "")
        }

        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        var tAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var isBT = false
        if AudioObjectGetPropertyData(deviceID, &tAddr, 0, nil, &tSize, &transport) == noErr {
            isBT = (transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
        }

        var cfName: Unmanaged<CFString>?
        var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nAddr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name = ""
        if AudioObjectGetPropertyData(deviceID, &nAddr, 0, nil, &nSize, &cfName) == noErr,
           let value = cfName?.takeUnretainedValue() as String? {
            name = value
        }
        return (isBT, name)
    }
    #endif
}
