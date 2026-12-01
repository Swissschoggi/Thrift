import Foundation

enum SupabaseConfig {
    static let projectURL = "https://kpxjcwyhqemmgershtyj.supabase.co"
    static let anonKey = "sb_publishable_68P85ScB-19_iZ0mHnQF2Q_xZTR_BJK"

    static var isConfigured: Bool {
        !projectURL.contains("YOUR-PROJECT-REF")
            && !anonKey.contains("YOUR-ANON-KEY")
            && !anonKey.isEmpty
            && URL(string: projectURL) != nil
    }
}
