import SwiftUI
import AppKit

/// 「关于」页面：应用名称、开发者、个人网站，以及 MIT 协议与 GitHub 地址。
struct AboutView: View {
    static let size = CGSize(width: 420, height: 384)

    let version: String

    private static let developer = "林晓州"
    private static let websiteURL = URL(string: "https://linxiaozhou.com")!
    private static let repoURL = URL(string: "https://github.com/KKDestiny/MonitorBar")!
    private static let licenseURL = URL(string: "https://github.com/KKDestiny/MonitorBar/blob/main/LICENSE")!

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().padding(.horizontal, 24)
            VStack(spacing: 10) {
                row(label: "开发者") {
                    Text(Self.developer)
                        .font(Theme.font(12, weight: .semibold))
                        .textSelection(.enabled)
                }
                row(label: "个人网站") {
                    link("https://linxiaozhou.com", to: Self.websiteURL, mono: true)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 15)
            Divider().padding(.horizontal, 24)
            footer
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)
            Text("MonitorBar")
                .font(.system(size: 21, weight: .bold))
            Text("版本 \(version)")
                .font(Theme.font(11))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 24)
        .padding(.bottom, 16)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                label("开源协议")
                Text("MIT License")
                    .font(Theme.font(12, weight: .semibold))
                Spacer()
                Link("查看全文", destination: Self.licenseURL)
                    .font(Theme.font(10))
                    .help("在 GitHub 上查看 LICENSE")
            }
            Text("Copyright (c) 2026 \(Self.developer)。按 MIT 协议开源，可自由使用、修改与分发。")
                .font(Theme.font(10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 1)
            row(label: "GitHub") {
                link("https://github.com/KKDestiny/MonitorBar", to: Self.repoURL, mono: true)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(11, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 64, alignment: .leading)
    }

    private func row<Content: View>(label text: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            label(text)
            content()
            Spacer(minLength: 0)
        }
    }

    private func link(_ text: String, to url: URL, mono: Bool) -> some View {
        Link(destination: url) {
            HStack(spacing: 4) {
                Text(text)
                    .font(Theme.font(11, weight: .medium, mono: mono))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .help(url.absoluteString)
    }
}
