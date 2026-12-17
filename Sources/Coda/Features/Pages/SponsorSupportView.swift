import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Native in-app Sponsor & 1-on-1 Custom Development page linked to the developer's Afdian page.
struct SponsorSupportView: View {
    @Environment(\.openURL) private var openURL
    @State private var customAmountText: String = "100"
    private let info = AppAboutInfo()

    private static let quickAmounts = [10, 30, 50, 100, 200, 500]
    private static let customDevThreshold = 100

    private var sponsorURL: URL? { info.customSponsorURL }

    private var parsedCustomAmount: Int? {
        let digits = customAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(digits), value > 0 else { return nil }
        return value
    }

    private var qualifiesForCustomDev: Bool {
        (parsedCustomAmount ?? 0) >= Self.customDevThreshold
    }

    var body: some View {
        SettingsPageForm {
            Section {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.58, green: 0.42, blue: 0.90), Color(red: 0.95, green: 0.36, blue: 0.56)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 64, height: 64)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    Text("赞助支持与专属定制")
                        .font(.title3.weight(.bold))
                    Text("Coda 增强版坚持开源免费维护（91vrvd）。欢迎通过爱发电选择固定方案或自定义金额支持；凡赞助或自选金额达到 ¥100 及以上，均支持 1 对 1 单独定制功能与设备深度优化。")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }

            Section {
                ForEach(AppAboutInfo.SponsorTier.all) { tier in
                    Button {
                        openSponsorPage()
                    } label: {
                        tierRow(tier)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("爱发电赞助与定制方案")
            } footer: {
                Text("内置 3 个常用方案（¥5 小太阳 / ¥20 大太阳 / ¥100 专属定制）及自选金额，点击任意档位即可直达爱发电主页完成支持。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("¥")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color(red: 0.58, green: 0.42, blue: 0.90))
                        TextField("输入自定义金额（元）", text: $customAmountText)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .font(.body.weight(.semibold).monospacedDigit())
                        if qualifiesForCustomDev {
                            Text("可享 1 对 1 专属定制")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(red: 0.58, green: 0.42, blue: 0.90), in: Capsule())
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.quickAmounts, id: \.self) { amount in
                                let selected = parsedCustomAmount == amount
                                Button {
                                    customAmountText = "\(amount)"
                                } label: {
                                    Text(amount >= Self.customDevThreshold ? "¥\(amount) · 定制" : "¥\(amount)")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(selected ? .white : .primary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            selected
                                                ? AnyShapeStyle(Color(red: 0.58, green: 0.42, blue: 0.90))
                                                : AnyShapeStyle(Color.primary.opacity(0.08)),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(
                        qualifiesForCustomDev
                            ? "已达到 ¥100 及以上定制门槛：前往爱发电选择「自选金额」输入 ¥\(parsedCustomAmount ?? 100) 完成发电后，直接在爱发电私信发送你的机型与功能需求即可单独定制。"
                            : "支持任意自定义金额打赏；单笔或自选金额达到 ¥100 及以上即可享 1 对 1 单独定制与设备深度优化。"
                    )
                    .font(Theme.Typography.caption)
                    .foregroundStyle(qualifiesForCustomDev ? Color(red: 0.58, green: 0.42, blue: 0.90) : .secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Button {
                        openSponsorPage()
                    } label: {
                        HStack {
                            Image(systemName: "bolt.heart.fill")
                            if let amount = parsedCustomAmount {
                                Text("前往爱发电 · 自选金额发电 ¥\(amount)")
                            } else {
                                Text("前往爱发电 · 自选金额发电")
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.58, green: 0.42, blue: 0.90))
                }
                .padding(.vertical, 4)
            } header: {
                Text("自定义金额发电（满 ¥100 可单独定制）")
            }

            Section {
                Button {
                    openSponsorPage()
                } label: {
                    HStack {
                        Label("打开爱发电创作者主页", systemImage: "safari.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("ifdian.net/a/91vrvd")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    copySponsorLink()
                } label: {
                    HStack {
                        Label("复制爱发电主页链接", systemImage: "doc.on.doc")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("微信 / 浏览器打开")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } footer: {
                Text("所有赞助均为完全自愿行为，不影响开源版本本身的免费使用。")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPageTitle("赞助支持与专属定制")
    }

    private func tierRow(_ tier: AppAboutInfo.SponsorTier) -> some View {
        let isCustom = tier.id == "custom-dev" || tier.id == "custom-amount"
        let accent: Color = tier.id == "custom-dev"
            ? Color(red: 0.58, green: 0.42, blue: 0.90)
            : (tier.id == "custom-amount" ? .pink : .orange)

        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: tier.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(tier.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let badge = tier.badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(isCustom ? accent : Theme.accent, in: Capsule())
                    }
                    Spacer()
                    Text(tier.price)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(accent)
                }

                Text(tier.summary)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !tier.perks.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(tier.perks, id: \.self) { perk in
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(accent.opacity(0.85))
                                Text(perk)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func openSponsorPage() {
        guard let url = sponsorURL else { return }
        openURL(url)
    }

    private func copySponsorLink() {
        guard let url = sponsorURL else { return }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = url.absoluteString
        #endif
        ToastCenter.shared.show("已复制爱发电链接：\(url.absoluteString)")
    }
}
