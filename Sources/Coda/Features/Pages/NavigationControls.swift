import SwiftUI

struct NavigationControls: View {
    let item: FeatureControl
    @AppStorage(HostFeature.customNavigation.key) private var custom = false
    @AppStorage(NavigationPreferences.launchKey) private var launch = IOSTab.home
    @AppStorage(NavigationPreferences.orderKey) private var order = NavigationPreferences.standard
    @AppStorage(HostFeature.readingSize.key) private var reading = false
    @AppStorage(ReadingLayout.sizeKey) private var size = 0
    #if os(macOS)
    @AppStorage(HostFeature.interfaceScale.key) private var scale = false
    @AppStorage(ReadingLayout.zoomKey) private var zoom = 100
    #endif
    private var tabs: [IOSTab] { NavigationPreferences.tabs(order) }

    var body: some View {
        if item == .navigation {
            Toggle("自定义启动页与标签顺序", isOn: $custom)
            if custom {
                Picker("下次启动时打开", selection: $launch) {
                    ForEach(IOSTab.allCases, id: \.self) { tab in
                        Text(tab.navigationTitle).tag(tab)
                    }
                }
                ForEach(tabs, id: \.self) { tab in
                    HStack {
                        Text(tab.navigationTitle)
                        Spacer()
                        moveButton(tab, by: -1)
                        moveButton(tab, by: 1)
                    }
                }
                Button("恢复默认顺序") { order = NavigationPreferences.standard }
            }
            Text("适用于 iPhone 和 Mac 紧凑窗口的三项标签栏。侧边栏、横屏快捷入口和固定式胶囊保留原布局。")
                .font(.caption).foregroundStyle(.secondary)
        }
        if item == .reading {
            Toggle("单独调整界面字号", isOn: $reading)
                .onChange(of: reading) { isOn in
                    if isOn && size == 0 { size = 1 }
                }
            if reading {
                Picker("文字大小", selection: $size) {
                    Text("较小").tag(-1)
                    Text("默认").tag(0)
                    Text("较大").tag(1)
                    Text("更大").tag(2)
                }
                Text("打开后立即生效；保留系统辅助功能大字和歌词独立字号。").font(.caption).foregroundStyle(.secondary)
            }
        }
        #if os(macOS)
        if item == .scale {
            Toggle("缩放主窗口内容", isOn: $scale)
                .onChange(of: scale) { isOn in
                    if isOn && zoom == 100 { zoom = 110 }
                }
            if scale {
                Stepper("界面比例 \(zoom)%", value: $zoom, in: 85...125, step: 5)
                Text("打开后立即生效；小窗口会限制放大比例。").font(.caption).foregroundStyle(.secondary)
            }
        }
        #endif
    }

    private func moveButton(_ tab: IOSTab, by delta: Int) -> some View {
        let index = tabs.firstIndex(of: tab) ?? 0
        let target = index + delta
        return Button {
            var next = tabs
            guard next.indices.contains(target) else { return }
            next.swapAt(index, target)
            order = next.map(\.rawValue).joined(separator: ",")
        } label: {
            Image(systemName: delta < 0 ? "arrow.up" : "arrow.down")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(delta < 0 ? "上移" : "下移")\(tab.navigationTitle)")
        .disabled(!tabs.indices.contains(target))
    }
}

extension IOSTab {
    var navigationTitle: String {
        switch self {
        case .home: "推荐"
        case .search: "探索"
        case .library: "音乐库"
        }
    }
}

struct ReadingLayout: ViewModifier {
    static let sizeKey = "settings.host.sizeStep"
    static let zoomKey = "settings.host.zoomPercent"
    @Environment(\.dynamicTypeSize) private var systemSize
    @AppStorage(HostFeature.readingSize.key) private var reading = false
    @AppStorage(Self.sizeKey) private var step = 0
    #if os(macOS)
    @AppStorage(HostFeature.interfaceScale.key) private var scale = false
    @AppStorage(Self.zoomKey) private var zoom = 100
    @State private var containerSize: CGSize = .zero
    #endif

    static func size(_ system: DynamicTypeSize, step: Int) -> DynamicTypeSize {
        let sizes = DynamicTypeSize.allCases.filter { !$0.isAccessibilitySize }
        guard let i = sizes.firstIndex(of: system) else { return system }
        return sizes[min(sizes.count - 1, max(0, i + min(2, max(-1, step))))]
    }

    static func factor(_ percent: Int, in size: CGSize) -> CGFloat {
        let maximum = max(1, min(size.width / 640, size.height / 480))
        return min(maximum, CGFloat(min(125, max(85, percent))) / 100)
    }

    func body(content: Content) -> some View {
        let adjusted = reading && step != 0 ? Self.size(systemSize, step: step) : systemSize
        #if os(macOS)
        let activeScale = scale && zoom != 100 && containerSize.width > 0 && containerSize.height > 0
        let factor = activeScale ? Self.factor(zoom, in: containerSize) : 1
        let base = content
            .environment(\.dynamicTypeSize, adjusted)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { containerSize = $0 }
        if activeScale {
            base
                .frame(width: containerSize.width / factor,
                       height: containerSize.height / factor)
                .scaleEffect(factor, anchor: .topLeading)
        } else {
            base
        }
        #else
        content.environment(\.dynamicTypeSize, adjusted)
        #endif
    }
}
