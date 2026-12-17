import AVFoundation
#if os(macOS)
import CoreAudio
#endif
import Foundation

/// Monitors the active audio output route across iOS and macOS to detect
/// Bluetooth headphones, speakers, and car head units (A2DP / HFP / CarAudio),
/// powering Car Driving Mode auto-entry and Bluetooth AVRCP metadata refreshes.
@MainActor
final class BluetoothAudioMonitor: ObservableObject {
    static let shared = BluetoothAudioMonitor()

    @Published private(set) var isBluetoothConnected: Bool = false
    @Published private(set) var isCarAudioConnected: Bool = false
    @Published private(set) var outputDeviceName: String = ""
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
        for port in outputs {
            if name.isEmpty { name = port.portName }
            switch port.portType {
            case .carAudio:
                car = true
                name = port.portName
            case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                bt = true
                name = port.portName
            default:
                break
            }
        }
        isBluetoothConnected = bt
        isCarAudioConnected = car
        outputDeviceName = name
        #else
        let info = Self.detectMacOutputDevice()
        isBluetoothConnected = info.isBluetooth
        isCarAudioConnected = false
        outputDeviceName = info.name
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
