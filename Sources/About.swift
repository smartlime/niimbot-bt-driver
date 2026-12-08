import AppKit

@MainActor
enum AboutPanel {
    static func show() {
        let site = "https://varnakov.ru/"
        let repository = "https://github.com/smartlime/niimbot-bt-driver"
        let text = """
        Print to a Niimbot B1 Pro over Bluetooth from any Mac app that supports printing.

        © 2026 by Evgeny Varnakov
        \(site)
        \(repository)
        """
        let alignment = NSMutableParagraphStyle()
        alignment.alignment = .center
        let credits = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: alignment
        ])
        for link in [site, repository] {
            if let url = URL(string: link) {
                credits.addAttribute(.link, value: url, range: (text as NSString).range(of: link))
            }
        }

        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Niimbot BT Driver",
            .credits: credits
        ])
    }
}
