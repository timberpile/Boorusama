import UIKit
import Flutter
import CryptoKit
import Network
import flutter_local_notifications

private final class SearchRefreshEnvironmentChannel: NSObject, FlutterStreamHandler {
  private let method: FlutterMethodChannel
  private let events: FlutterEventChannel
  private let monitor = NWPathMonitor()
  private var path: NWPath?
  private var sink: FlutterEventSink?
  private var powerObserver: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    method = FlutterMethodChannel(name: "boorusama/search_refresh_environment", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "boorusama/search_refresh_environment/events", binaryMessenger: messenger)
    super.init()
    method.setMethodCallHandler { [weak self] call, result in
      if call.method == "snapshot" { result(self?.snapshot() ?? [:]) }
      else { result(FlutterMethodNotImplemented) }
    }
    events.setStreamHandler(self)
    monitor.pathUpdateHandler = { [weak self] path in
      DispatchQueue.main.async {
        self?.path = path
        self?.emit()
      }
    }
    monitor.start(queue: DispatchQueue(label: "boorusama.searchRefreshEnvironment"))
    powerObserver = NotificationCenter.default.addObserver(
      forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
    ) { [weak self] _ in self?.emit() }
  }

  private func snapshot() -> [String: Any] {
    var value: [String: Any] = ["batterySaver": ProcessInfo.processInfo.isLowPowerModeEnabled]
    if let path {
      if path.status == .satisfied {
        let transports = [(NWInterface.InterfaceType.wifi, "wifi"), (.wiredEthernet, "ethernet"), (.cellular, "mobile")]
          .filter { path.usesInterfaceType($0.0) }.map { $0.1 }
        value["transport"] = transports.count == 1 ? transports[0] : "unknown"
        value["metered"] = path.isExpensive || path.isConstrained
      } else {
        value["transport"] = "none"
      }
    }
    return value
  }
  private func emit() { sink?(snapshot()) }
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    emit()
    return nil
  }
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
  deinit {
    monitor.cancel()
    if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var appPrivacyChannel: AppPrivacyChannel?
  private var searchRefreshEnvironmentChannel: SearchRefreshEnvironmentChannel?
  private var receivedExportChannel: ReceivedExportChannel?
  private var exportClipboardChannel: ExportClipboardChannel?
  private var webViewCookieChannel: WebViewCookieChannel?
  private var pendingExportURLs: [URL] = []

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    if let url = launchOptions?[.url] as? URL, isExportFileURL(url) {
      pendingExportURLs.append(url)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
        GeneratedPluginRegistrant.register(with: registry)
    }

    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AppPrivacyChannel"
    ) else { return }
    appPrivacyChannel = AppPrivacyChannel(messenger: registrar.messenger())
    searchRefreshEnvironmentChannel = SearchRefreshEnvironmentChannel(messenger: registrar.messenger())
    appPrivacyChannel?.register()
    receivedExportChannel = ReceivedExportChannel(messenger: registrar.messenger())
    receivedExportChannel?.register()
    exportClipboardChannel = ExportClipboardChannel(messenger: registrar.messenger())
    exportClipboardChannel?.register()
    webViewCookieChannel = WebViewCookieChannel(messenger: registrar.messenger())
    webViewCookieChannel?.register()
    pendingExportURLs.forEach { receivedExportChannel?.receive($0) }
    pendingExportURLs.removeAll()
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard isExportFileURL(url) else {
      return super.application(app, open: url, options: options)
    }
    if let channel = receivedExportChannel {
      channel.receive(url)
    } else {
      pendingExportURLs.append(url)
    }
    return true
  }

  private func isExportFileURL(_ url: URL) -> Bool {
    url.isFileURL && ["bsexport", "bslink"].contains(url.pathExtension.lowercased())
  }
}

private final class ExportClipboardChannel {
  private static let channelName = "com.timberpile.boorusama/export_clipboard"
  private static let exportUTI = "com.timberpile.boorusama.export"
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
  }

  func register() {
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any]
      guard arguments?["uti"] as? String == Self.exportUTI else {
        result(FlutterError(code: "invalid_export", message: nil, details: nil))
        return
      }
      switch call.method {
      case "writeExport":
        guard let text = arguments?["text"] as? String,
              let sensitive = arguments?["sensitive"] as? Bool else {
          result(FlutterError(code: "invalid_export", message: nil, details: nil))
          return
        }
        UIPasteboard.general.setItems([[
          Self.exportUTI: text,
          "public.utf8-plain-text": text,
        ]], options: sensitive ? [.localOnly: true] : [:])
        result(nil)
      case "containsExport":
        result(UIPasteboard.general.contains(pasteboardTypes: [Self.exportUTI]))
      case "readExport":
        result(UIPasteboard.general.value(forPasteboardType: Self.exportUTI) as? String)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

private final class ReceivedExportChannel: NSObject, FlutterStreamHandler {
  private static let eventChannelName = "com.timberpile.boorusama/received_exports"
  private static let methodChannelName = "com.timberpile.boorusama/received_exports_methods"
  private static let maxExportBytes: Int64 = 512 * 1024 * 1024

  private let eventChannel: FlutterEventChannel
  private let methodChannel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "com.timberpile.boorusama.received-exports")
  private var eventSink: FlutterEventSink?
  private var pending: [[String: String]] = []

  init(messenger: FlutterBinaryMessenger) {
    eventChannel = FlutterEventChannel(
      name: Self.eventChannelName,
      binaryMessenger: messenger
    )
    methodChannel = FlutterMethodChannel(
      name: Self.methodChannelName,
      binaryMessenger: messenger
    )
  }

  func register() {
    eventChannel.setStreamHandler(self)
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "takePendingExports", let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.pending)
      self.pending.removeAll()
    }
  }

  func receive(_ url: URL) {
    queue.async { [weak self] in
      guard let self, let event = self.stage(url) else { return }
      DispatchQueue.main.async { self.publish(event) }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    pending.forEach { events($0) }
    pending.removeAll()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func stage(_ source: URL) -> [String: String]? {
    let isLink = source.pathExtension.lowercased() == "bslink"
    let fileExtension = isLink ? "bslink" : "bsexport"
    let maxBytes: Int64 = isLink ? 16 * 1024 : Self.maxExportBytes
    func failedDelivery() -> [String: String]? {
      isLink ? ["id": UUID().uuidString, "kind": "link", "error": "unreadable"] : nil
    }
    let accessed = source.startAccessingSecurityScopedResource()
    defer { if accessed { source.stopAccessingSecurityScopedResource() } }
    let manager = FileManager.default
    guard let cache = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
      return failedDelivery()
    }
    let directory = cache.appendingPathComponent("received_exports", isDirectory: true)
    try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
    let pendingURL = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("part")
    guard let input = InputStream(url: source),
          let output = OutputStream(url: pendingURL, append: false) else { return failedDelivery() }
    input.open()
    output.open()
    defer {
      input.close()
      output.close()
      try? manager.removeItem(at: pendingURL)
    }

    var hasher = SHA256()
    var total: Int64 = 0
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while input.hasBytesAvailable {
      let count = input.read(&buffer, maxLength: buffer.count)
      if count < 0 { return failedDelivery() }
      if count == 0 { break }
      total += Int64(count)
      if total > maxBytes { return failedDelivery() }
      hasher.update(data: Data(buffer[0..<count]))
      if output.write(buffer, maxLength: count) != count { return failedDelivery() }
    }
    let id = isLink ? UUID().uuidString : hasher.finalize().map { String(format: "%02x", $0) }.joined()
    let completed = directory.appendingPathComponent(id).appendingPathExtension(fileExtension)
    if !manager.fileExists(atPath: completed.path) {
      do { try manager.moveItem(at: pendingURL, to: completed) } catch { return failedDelivery() }
    }
    return [
      "id": id,
      "path": completed.path,
      "displayName": source.lastPathComponent.isEmpty ? "received.\(fileExtension)" : source.lastPathComponent,
      "kind": isLink ? "link" : "export",
    ]
  }

  private func publish(_ event: [String: String]) {
    if let eventSink {
      eventSink(event)
    } else {
      pending.append(event)
    }
  }
}
