import Foundation
import IOISupabase

/// The real server, once project.yml names one. Until then the app runs on the demo world.
/// Both values are public by design: the database's access rules protect the data.
let liveServer: SupabaseBackend? = {
    guard !isDemoRun,
          let address = Bundle.main.object(forInfoDictionaryKey: "ServerURL") as? String,
          let key = Bundle.main.object(forInfoDictionaryKey: "ServerKey") as? String, !key.isEmpty,
          let url = URL(string: address), url.scheme == "https" else { return nil }
    return SupabaseBackend(url: url, publishableKey: key)
}()
