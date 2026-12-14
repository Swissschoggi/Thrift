import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private var sharedTitle: String?
    private var sharedText: String?
    private var pendingURL: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        handleSharedItem()
    }

    private func handleSharedItem() {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let attachments = item.attachments,
              !attachments.isEmpty else {
            showError("That share didn't include a link.")
            return
        }

        sharedTitle = item.attributedTitle?.string
        sharedText = item.attributedContentText?.string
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
                    let text = (item as? String)
                        ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                    if let text, let url = self?.extractURL(from: text) {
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

    private func extractURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }

        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(location: 0, length: (text as NSString).length)
        return detector?.firstMatch(in: text, options: [], range: range)?.url
    }

    private func finish(with url: URL) {
        guard isGoogleMapsURL(url) else {
            showError("That link isn't a Google Maps link.")
            return
        }

        pendingURL = url
        let matches = SharedImportMatcher.matches(urlString: url.absoluteString,
                                                  title: sharedTitle,
                                                  text: sharedText,
                                                  knownShops: SharedImportStore.knownShops())
        showPreview(for: url, matches: matches)
    }

    private func showPreview(for url: URL, matches: [SharedImportMatch]) {
        view.subviews.forEach { $0.removeFromSuperview() }

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            content.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24)
        ])

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        let cardStack = UIStackView()
        cardStack.axis = .vertical
        cardStack.spacing = 14
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)

        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18)
        ])

        let iconConfiguration = UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
        let iconView = UIImageView(image: UIImage(systemName: "map.fill", withConfiguration: iconConfiguration))
        iconView.tintColor = .systemBrown
        iconView.contentMode = .scaleAspectFit
        iconView.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let titleLabel = UILabel()
        titleLabel.text = "Import to Thrift"
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        let linkKind = isLikelyListURL(url) ? "Google Maps list link" : "Google Maps link"
        let subtitleLabel = UILabel()
        subtitleLabel.text = "\(linkKind) ready to review. Thrift will check the places against your shops before importing."
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        let previewBox = makePreviewBox(for: url, linkKind: linkKind)

        cardStack.addArrangedSubview(iconView)
        cardStack.addArrangedSubview(titleLabel)
        cardStack.addArrangedSubview(subtitleLabel)
        cardStack.addArrangedSubview(previewBox)

        if !matches.isEmpty {
            let heading = UILabel()
            heading.text = "Already in your library"
            heading.font = .preferredFont(forTextStyle: .headline)
            heading.adjustsFontForContentSizeCategory = true
            cardStack.addArrangedSubview(heading)

            for match in matches {
                cardStack.addArrangedSubview(makeMatchRow(match))
            }
        } else {
            let hint = UILabel()
            hint.text = "No saved matches found yet — Thrift will match this link when you review the import."
            hint.font = .preferredFont(forTextStyle: .caption1)
            hint.adjustsFontForContentSizeCategory = true
            hint.textColor = .secondaryLabel
            hint.numberOfLines = 0
            cardStack.addArrangedSubview(hint)
        }

        content.addArrangedSubview(card)

        let importButton = makePrimaryButton(title: "Import to Thrift",
                                             systemImage: "arrow.up.forward.app") { [weak self] in
            self?.importPendingURL()
        }
        content.addArrangedSubview(importButton)

        let cancelButton = makeSecondaryButton(title: "Cancel") { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        content.addArrangedSubview(cancelButton)
    }

    private func makePreviewBox(for url: URL, linkKind: String) -> UIView {
        let box = UIView()
        box.backgroundColor = .tertiarySystemGroupedBackground
        box.layer.cornerRadius = 12
        box.layer.cornerCurve = .continuous

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12)
        ])

        let heading = UILabel()
        let trimmedTitle = sharedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        heading.text = trimmedTitle.isEmpty ? linkKind : trimmedTitle
        heading.font = .preferredFont(forTextStyle: .subheadline)
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 2
        stack.addArrangedSubview(heading)

        let urlLabel = UILabel()
        urlLabel.text = url.absoluteString
        urlLabel.font = .preferredFont(forTextStyle: .caption1)
        urlLabel.adjustsFontForContentSizeCategory = true
        urlLabel.textColor = .secondaryLabel
        urlLabel.numberOfLines = 2
        urlLabel.lineBreakMode = .byTruncatingMiddle
        stack.addArrangedSubview(urlLabel)

        let trimmedText = sharedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedText.isEmpty,
           trimmedText != url.absoluteString,
           trimmedText != trimmedTitle {
            let snippet = UILabel()
            snippet.text = trimmedText
            snippet.font = .preferredFont(forTextStyle: .caption2)
            snippet.adjustsFontForContentSizeCategory = true
            snippet.textColor = .secondaryLabel
            snippet.numberOfLines = 3
            stack.addArrangedSubview(snippet)
        }

        return box
    }

    private func makeMatchRow(_ match: SharedImportMatch) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
        icon.tintColor = .systemGreen
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)

        let nameLabel = UILabel()
        nameLabel.text = match.shop.name
        nameLabel.font = .preferredFont(forTextStyle: .subheadline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.numberOfLines = 1

        let detailLabel = UILabel()
        let reason = match.reason == .nearby ? "Nearby match" : "Name match"
        detailLabel.text = match.shop.address.isEmpty
            ? reason
            : "\(reason) · \(match.shop.address)"
        detailLabel.font = .preferredFont(forTextStyle: .caption1)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 2

        let labels = UIStackView(arrangedSubviews: [nameLabel, detailLabel])
        labels.axis = .vertical
        labels.spacing = 2

        let openButton = UIButton(type: .system)
        openButton.setTitle("Open", for: .normal)
        openButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        openButton.setContentHuggingPriority(.required, for: .horizontal)
        openButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        openButton.addAction(UIAction { [weak self] _ in
            self?.openShop(match.shop)
        }, for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [icon, labels, openButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        return row
    }

    private func makePrimaryButton(title: String,
                                   systemImage: String?,
                                   action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        if let systemImage {
            config.image = UIImage(systemName: systemImage)
            config.imagePadding = 8
        }
        config.baseBackgroundColor = .systemBrown
        config.baseForegroundColor = .white
        config.cornerStyle = .large
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)

        let button = UIButton(configuration: config,
                              primaryAction: UIAction { _ in action() })
        return button
    }

    private func makeSecondaryButton(title: String,
                                     action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = .secondaryLabel
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)

        let button = UIButton(configuration: config,
                              primaryAction: UIAction { _ in action() })
        return button
    }

    private func importPendingURL() {
        guard let pendingURL else { return }

        if let error = SharedImportStore.writePendingURL(pendingURL.absoluteString) {
            showError(error.localizedDescription)
            return
        }

        guard let hostURL = URL(string: "thrift://google-maps-import") else {
            showError("Thrift couldn't be opened. Try again.")
            return
        }

        openHost(hostURL,
                 failureMessage: "Thrift couldn't be opened. Check that both targets are signed with the App Group entitlement and that Thrift is installed.")
    }

    private func openShop(_ shop: SharedKnownShop) {
        var components = URLComponents()
        components.scheme = "thrift"
        components.host = "shop"
        components.queryItems = [URLQueryItem(name: "id", value: shop.id)]

        guard let url = components.url else {
            showError("Thrift couldn't open that shop. Try again.")
            return
        }

        openHost(url,
                 failureMessage: "Thrift couldn't be opened. Check that Thrift is installed.")
    }

    private func openHost(_ url: URL, failureMessage: String) {
        guard let context = extensionContext else { return }
        context.open(url) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if opened {
                    self.extensionContext?.completeRequest(returningItems: nil)
                } else {
                    self.showError(failureMessage)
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

    private func isLikelyListURL(_ url: URL) -> Bool {
        let text = url.absoluteString.lowercased()
        return text.contains("/placelists/")
            || text.contains("/list/")
            || text.contains("data=")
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
