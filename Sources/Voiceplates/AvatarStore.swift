import AppKit

/// Loads profile pictures once and keeps them, so rows don't flicker each time someone speaks.
@MainActor
final class AvatarStore: ObservableObject {
    static let shared = AvatarStore()
    @Published private var images: [URL: NSImage] = [:]
    private var requested: Set<URL> = []

    func image(for url: URL?) -> NSImage? { url.flatMap { images[$0] } }

    func load(_ url: URL?) {
        guard let url, requested.insert(url).inserted else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) {
                images[url] = image
            } else {
                requested.remove(url)
            }
        }
    }
}
