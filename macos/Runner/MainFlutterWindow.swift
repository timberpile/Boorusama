import Cocoa
import CryptoKit
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var appPrivacyChannel: AppPrivacyChannel?
  private var receivedExportChannel: ReceivedExportChannel?
  private var exportClipboardChannel: ExportClipboardChannel?
  private var webViewCookieChannel: WebViewCookieChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    appPrivacyChannel = AppPrivacyChannel(
      window: self,
      messenger: flutterViewController.engine.binaryMessenger
    )
    appPrivacyChannel?.register()
    receivedExportChannel = ReceivedExportChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )
    receivedExportChannel?.register()
    exportClipboardChannel = ExportClipboardChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )
    exportClipboardChannel?.register()
    webViewCookieChannel = WebViewCookieChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )
    webViewCookieChannel?.register()
    (NSApplication.shared.delegate as? AppDelegate)?.installExportURLHandler {
      [weak self] url in self?.receivedExportChannel?.receive(url)
    }

    super.awakeFromNib()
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
      let pasteboard = NSPasteboard.general
      let exportType = NSPasteboard.PasteboardType(Self.exportUTI)
      switch call.method {
      case "writeExport":
        guard let text = arguments?["text"] as? String,
              let sensitive = arguments?["sensitive"] as? Bool else {
          result(FlutterError(code: "invalid_export", message: nil, details: nil))
          return
        }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: exportType),
              item.setString(text, forType: .string) else {
          result(FlutterError(code: "clipboard_write_failed", message: nil, details: nil))
          return
        }
        pasteboard.prepareForNewContents(with: sensitive ? .currentHostOnly : [])
        guard pasteboard.writeObjects([item]) else {
          result(FlutterError(code: "clipboard_write_failed", message: nil, details: nil))
          return
        }
        result(nil)
      case "containsExport":
        result(pasteboard.availableType(from: [exportType]) != nil)
      case "readExport":
        result(pasteboard.string(forType: exportType))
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
