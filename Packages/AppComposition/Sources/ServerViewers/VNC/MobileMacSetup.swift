#if os(iOS)
import HouseStyle
import SwiftUI

/// All entry points push the same offline instructions. They never contact the example address.
public struct MobileMacSetupLink: View {
    public init() {}

    public var body: some View {
        NavigationLink {
            MacSetupGuide()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "desktopcomputer")
                Text("Set up a Mac").fontWeight(.medium)
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
            }
            .foregroundStyle(MobileAccent.link)
            .mobileControlTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set up a Mac")
    }
}

private struct MacSetupGuide: View {
    @Environment(\.mobileRailOnLeft) private var railOnLeft

    var body: some View {
        GeometryReader { area in
            let pane = MobilePanes(size: area.size, division: area.activeDivision, preferLeft: railOnLeft).controls
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    step(1, "On the Mac you want to see") {
                        Text("Open **System Settings → General → Sharing**. Use the info button beside each service to turn it on and allow your account.")
                        VStack(spacing: 0) {
                            service("Remote Login", icon: "terminal")
                            Divider()
                            service("Screen Sharing", icon: "display")
                        }
                        .padding(.horizontal, MobileMetrics.inset).mobileCard()
                    }
                    step(2, "Find the address") {
                        Text("In **Remote Login**, look for the line starting with **ssh**. Copy the part after it. Here’s an example.")
                        Text("\(Text("alex").foregroundStyle(MobileAccent.link))@studio.local")
                            .font(.body.monospaced().weight(.medium)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, minHeight: MobileMetrics.row)
                            .padding(.horizontal, 12).mobileCard()
                            .accessibilityLabel("Example address, alex at studio dot local")
                        Text("Here **alex** is the short account name. **studio.local** is the Mac’s name on your network.")
                            .font(.subheadline).foregroundStyle(HouseColor.muted)
                    }
                    step(3, "Connect from RelayBar") {
                        Text("Enter your Mac’s address on the Hosts screen and connect over SSH. Verify the host key before you trust it.")
                        Text("Open **Screen → Screen Sharing**. Choose **Mac User**, enter the short name and the password you use to unlock that Mac, then tap **Connect**.")
                        Label("Starts in view-only mode. Turn on Control to click or type.", systemImage: "eye")
                            .font(.subheadline).foregroundStyle(HouseColor.muted)
                    }
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("If **Screen Sharing** is dimmed, check **Remote Management**. Only one can be active. Ask the administrator before changing a managed Mac.")
                            Text("For **Mac User**, use your Mac login password. Leave the separate VNC password option off.")
                            Text("Try the same private Wi-Fi first. For remote access, use a reachable private address or VPN. Keep port 5900 off the public internet.")
                        }.font(.subheadline).foregroundStyle(HouseColor.muted).padding(.bottom, 14)
                    } label: {
                        Text("Having trouble?").font(.headline).mobileControlTarget()
                    }
                    .padding(.horizontal, MobileMetrics.inset).mobileCard()
                }
                .frame(maxWidth: 484, alignment: .leading)
                .padding(20).frame(maxWidth: .infinity)
            }.inMobilePane(pane)
        }
        .background(HouseColor.paper)
        .navigationTitle("Set up a Mac")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(String(number)).font(.headline.monospacedDigit()).foregroundStyle(MobileAccent.link)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(MobileAccent.link.opacity(0.1), in: Circle())
                Text(title).font(.headline)
            }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func service(_ name: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 24)
            Text(name)
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill").foregroundStyle(HouseColor.running)
        }
        .frame(minHeight: MobileMetrics.row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + " should be on")
    }
}
#endif
