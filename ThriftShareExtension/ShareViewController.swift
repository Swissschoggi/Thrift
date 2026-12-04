import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        handleSharedItem()
    }

    private func handleSharedItem() {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let attachments = item.attachments,
              !attachments.isEmpty else {
            showError("That share didn't include a link.")
            return
        }

        loadURL(from: attachments, at: 0)
    }

    private func loadURL(from providers: [NSItemProvider], at index: Int) {
        guard index < providers.count else {
            showError("That share didn't include a Google Maps link.")
            return
        }

        let provider = providers[index]

        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if let url = item as? URL {
                        self?.finish(with: url)
                    } else if let url = item as? NSURL {
                        self?.finish(with: url as URL)
                    } else {
                        self?.loadURL(from: providers, at: index + 1)
                    }
                }
            }
            return
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if let text = item as? String,
                       let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        self?.finish(with: url)
                    } else if let data = item as? Data,
                              let text = String(data: data, encoding: .utf8),
                              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        self?.finish(with: url)
                    } else {
                        self?.loadURL(from: providers, at: index + 1)
                    }
                }
            }
            return
        }

        loadURL(from: providers, at: index + 1)
    }

    private func finish(with url: URL) {
        guard isGoogleMapsURL(url) else {
            showError("That link isn't a Google Maps list link.")
            return
        }

        if let error = SharedImportStore.writePendingURL(url.absoluteString) {
            showError(error.localizedDescription)
            return
        }

        guard let hostURL = URL(string: "thrift://google-maps-import") else {
            showError("Thrift couldn't be opened. Try again.")
            return
        }

        guard let context = extensionContext else { return }
        context.open(hostURL) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if opened {
                    self.extensionContext?.completeRequest(returningItems: nil)
                } else {
                    self.showError("Thrift couldn't be opened. Check that both targets are signed with the App Group entitlement and that Thrift is installed.")
                }
            }
        }
    }

    private func isGoogleMapsURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        let host = url.host?.lowercased() ?? ""
        return host == "maps.app.goo.gl"
            || host == "www.google.com"
            || host == "google.com"
            || host == "maps.google.com"
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "Can't import list",
                                      message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }
}
