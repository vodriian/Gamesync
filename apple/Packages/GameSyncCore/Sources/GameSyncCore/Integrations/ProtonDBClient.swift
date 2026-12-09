import Foundation

/// Optional independent ProtonDB tier fetch.
/// ProtonDB ratings are kept distinct from Valve's Steam Deck Verified status.
public struct ProtonDBClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchTier(appID: Int) async -> String? {
        guard let url = URL(string: "https://www.protondb.com/api/v1/reports/summaries/\(appID).json") else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("GameSync (personal game library)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(ProtonSummary.self, from: data)
            let tier = decoded.tier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let tier, !tier.isEmpty else { return nil }
            return tier
        } catch {
            return nil
        }
    }
}

private struct ProtonSummary: Decodable {
    let tier: String?
}
