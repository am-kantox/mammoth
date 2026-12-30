import BackgroundTasks
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let pollTaskIdentifier = "com.oeditus.mammoth.notification_poll"
  private static let defaultPollIntervalMinutes: Int = 15
  private static let darwinThreadIdentifier = "com.oeditus.mammoth.ACTIVITY"

  private static func configuredPollIntervalMinutes() -> Int {
    guard let raw = UserDefaults.standard.string(forKey: "flutter.mammoth_spartan_settings_v1"),
          let data = raw.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let minutes = json["notificationPollMinutes"] as? Int
    else {
      return defaultPollIntervalMinutes
    }
    return max(0, minutes)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 13.0, *) {
      BGTaskScheduler.shared.register(
        forTaskWithIdentifier: Self.pollTaskIdentifier,
        using: nil
      ) { task in
        if let refreshTask = task as? BGAppRefreshTask {
          self.handleNotificationPollTask(refreshTask)
        } else {
          task.setTaskCompleted(success: false)
        }
      }
      scheduleNotificationPoll()
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    if #available(iOS 13.0, *) {
      scheduleNotificationPoll()
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  @available(iOS 13.0, *)
  private func scheduleNotificationPoll() {
    let minutes = Self.configuredPollIntervalMinutes()
    if minutes <= 0 {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.pollTaskIdentifier)
      return
    }
    let request = BGAppRefreshTaskRequest(identifier: Self.pollTaskIdentifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: TimeInterval(minutes * 60))
    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      // Simulator or low-power mode may decline background refresh requests.
    }
  }

  @available(iOS 13.0, *)
  private func handleNotificationPollTask(_ task: BGAppRefreshTask) {
    if Self.configuredPollIntervalMinutes() <= 0 {
      task.setTaskCompleted(success: true)
      return
    }
    scheduleNotificationPoll()

    let pollTask = Task {
      await Self.pollAllAccountsForNotifications()
      task.setTaskCompleted(success: true)
    }

    task.expirationHandler = {
      pollTask.cancel()
    }
  }

  private static func compareActivityIds(_ a: String, _ b: String) -> Int {
    if a.count != b.count { return a.count < b.count ? -1 : 1 }
    if a == b { return 0 }
    return a < b ? -1 : 1
  }

  private static func maxId(_ a: String?, _ b: String?) -> String? {
    guard let a = a, !a.isEmpty else {
      return (b?.isEmpty == false) ? b : nil
    }
    guard let b = b, !b.isEmpty else { return a }
    return compareActivityIds(a, b) >= 0 ? a : b
  }

  private static func stripHtml(_ html: String) -> String {
    guard !html.isEmpty else { return "" }
    var text = html
      .replacingOccurrences(of: "<br\\s*/?>", with: " ", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: "</p\\s*>", with: " ", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
      .replacingOccurrences(of: "&amp;", with: "&")
      .replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&#39;", with: "'")
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if text.count > 180 {
      text = String(text.prefix(180))
    }
    return text
  }

  private static func pollAllAccountsForNotifications() async {
    let defaults = UserDefaults.standard
    guard let rawAccounts = defaults.string(forKey: "flutter.mammoth_accounts_v1"),
          let data = rawAccounts.data(using: .utf8),
          let accounts = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else {
      return
    }

    let center = UNUserNotificationCenter.current()

    for acct in accounts {
      let kind = acct["kind"] as? String ?? ""
      let isReadOnly = acct["isReadOnly"] as? Bool ?? false
      let accessToken = acct["accessToken"] as? String ?? ""
      let instanceUrl = (acct["instanceUrl"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      let accountId = acct["id"] as? String ?? ""

      guard kind == "mastodon", !isReadOnly, !accessToken.isEmpty,
            !instanceUrl.isEmpty, !accountId.isEmpty
      else {
        continue
      }

      let lastNotifiedKey = "flutter.mammoth_notif_last_notified_\(accountId)"
      let lastReadKey = "flutter.mammoth_notif_last_read_\(accountId)"
      let sinceId = maxId(defaults.string(forKey: lastNotifiedKey), defaults.string(forKey: lastReadKey))

      var urlString = "\(instanceUrl)/api/v1/notifications?limit=10"
      if let sinceId = sinceId,
         let encoded = sinceId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
        urlString += "&since_id=\(encoded)"
      }
      guard let url = URL(string: urlString) else { continue }

      var request = URLRequest(url: url)
      request.httpMethod = "GET"
      request.timeoutInterval = 10
      request.setValue("application/json", forHTTPHeaderField: "Accept")
      request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

      do {
        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode),
              let items = try? JSONSerialization.jsonObject(with: respData) as? [[String: Any]],
              !items.isEmpty
        else {
          continue
        }

        var newestId = ""
        for item in items {
          if let candidate = item["id"] as? String, !candidate.isEmpty,
             newestId.isEmpty || compareActivityIds(candidate, newestId) > 0 {
            newestId = candidate
          }
        }

        guard let existingSince = sinceId else {
          if !newestId.isEmpty {
            defaults.set(newestId, forKey: lastNotifiedKey)
          }
          continue
        }

        var delivered = 0
        for item in items {
          if delivered >= 5 { break }
          guard let id = item["id"] as? String, !id.isEmpty,
                compareActivityIds(id, existingSince) > 0
          else {
            continue
          }

          let type = item["type"] as? String ?? ""
          let account = item["account"] as? [String: Any]
          let displayName = (account?["display_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          let username = (account?["username"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          let actor = !displayName.isEmpty ? displayName : (!username.isEmpty ? username : "Someone")

          let title: String
          switch type {
          case "mention": title = "\(actor) mentioned you"
          case "reblog": title = "\(actor) boosted your post"
          case "favourite": title = "\(actor) liked your post"
          case "follow": title = "\(actor) followed you"
          case "follow_request": title = "\(actor) requested to follow you"
          case "poll": title = "A poll has ended"
          default: title = "\(actor) interacted with your post"
          }

          let status = item["status"] as? [String: Any]
          let rawHtml = status?["content"] as? String ?? ""
          let plainBody = stripHtml(rawHtml)
          let acctHandle = (account?["acct"] as? String).map { "@\($0)" } ?? ""

          let content = UNMutableNotificationContent()
          content.title = title
          content.body = plainBody.isEmpty ? acctHandle : plainBody
          content.sound = .default
          content.threadIdentifier = darwinThreadIdentifier

          let req = UNNotificationRequest(
            identifier: "mammoth_\(accountId)_\(id)",
            content: content,
            trigger: nil
          )
          try? await center.add(req)
          delivered += 1
        }

        if let nextWatermark = maxId(existingSince, newestId) {
          defaults.set(nextWatermark, forKey: lastNotifiedKey)
        }
      } catch {
        // Transient network errors stay quiet; next background refresh retries.
      }
    }
  }
}
