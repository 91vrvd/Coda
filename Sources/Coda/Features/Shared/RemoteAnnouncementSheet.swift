import SwiftUI

/// Presents remote developer announcements (holiday greetings, updates, or sponsor prompts)
/// when active, remaining completely invisible whenever `announcement.json` is disabled or empty.
struct RemoteAnnouncementHost: ViewModifier {
    @ObservedObject private var service = RemoteAnnouncementService.shared
    @ObservedObject private var settings = SettingsManager.shared

    func body(content: Content) -> some View {
        content
            .onAppear {
                service.checkOnLaunchIfNeeded()
            }
            .sheet(item: $service.activeAnnouncement) { item in
                RemoteAnnouncementCardSheet(announcement: item) {
                    service.dismissCurrent(remember: item.effectiveShowOnce)
                }
                #if os(iOS)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                #endif
            }
    }
}

private struct RemoteAnnouncementCardSheet: View {
    let announcement: RemoteAnnouncement
    let onDismiss: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let badge = announcement.badge?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !badge.isEmpty {
                        Text(badge)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                    }

                    if let imageURL = announcement.resolvedImageURL {
                        AsyncImage(url: imageURL) { phase in
                            switch phase {
                            case .success(let img):
                                img
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxHeight: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                            default:
                                EmptyView()
                            }
                        }
                    }

                    VStack(spacing: 10) {
                        if !announcement.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(announcement.title)
                                .font(.title2.weight(.bold))
                                .multilineTextAlignment(.center)
                        }
                        if !announcement.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(announcement.message)
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    VStack(spacing: 10) {
                        if let ctaURL = announcement.resolvedCTAURL {
                            let ctaTitle = announcement.ctaTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
                            Button {
                                openURL(ctaURL)
                                onDismiss()
                            } label: {
                                Label(
                                    (ctaTitle?.isEmpty == false ? ctaTitle! : "前往查看"),
                                    systemImage: "arrow.up.right.circle.fill"
                                )
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                        }

                        Button {
                            onDismiss()
                        } label: {
                            Text(announcement.id == "preview-sample" ? "关闭预览" : "我知道了")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(22)
            }
            .navigationTitle("开发者公告")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { onDismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, idealWidth: 440, minHeight: 340, idealHeight: 420)
        #endif
    }
}
