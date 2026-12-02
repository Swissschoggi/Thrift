import Foundation

extension SupabaseService {
    func fetchAdminStats() async throws -> AdminDashboardStats {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/rpc/admin_dashboard_stats",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(AdminDashboardStats.self, from: data)
    }
}
