import Foundation

enum SupabaseConfig {
    static let projectURL = "https://YOUR-PROJECT-REF.supabase.co"
    static let anonKey = "YOUR-ANON-KEY"

    static var isConfigured: Bool {
        !projectURL.contains("YOUR-PROJECT-REF")
            && !anonKey.contains("YOUR-ANON-KEY")
            && !anonKey.isEmpty
            && URL(string: projectURL) != nil
    }
}
