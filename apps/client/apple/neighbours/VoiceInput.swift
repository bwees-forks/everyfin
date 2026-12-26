import AVFoundation
import Speech

#if os(macOS)
  import Cocoa
  import FlutterMacOS
#else
  import Flutter
  import UIKit
#endif

/// Has the system write down what somebody says. The microphone is on from "listen" to its answer. Where the device can do that
/// by itself, nothing of it goes to Apple. The names are those of `lib/platform/shared/host_voice_input.dart`.
final class VoiceInput {
  private let channel: FlutterMethodChannel
  private var hearing: Hearing?

  /// Who the page has named, and whether it has said that nothing leaves the device. That can change while the app is open.
  private var named: (transcriber: SFSpeechRecognizer, stays: Bool)?

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "client/voice", binaryMessenger: messenger)
    channel.setMethodCallHandler { [unowned self] call, result in
      switch call.method {
      case "find":
        named = findTranscriber().map { ($0, $0.supportsOnDeviceRecognition) }
        result(named.map { ["way": $0.stays ? "stays" : "sent", "name": "Apple"] })
      case "ask":
        ask(result)
      case "openSettings":
        openSettings()
        result(nil)
      case "listen":
        listen(result)
      case "finish":
        hearing?.finish()
        result(nil)
      case "stop":
        hearing?.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit { hearing?.stop() }

  /// Nil without a microphone, and where the language of the device is none that Apple knows.
  private func findTranscriber() -> SFSpeechRecognizer? {
    AVCaptureDevice.default(for: .audio) == nil ? nil : SFSpeechRecognizer()
  }

  /// The system asks once about each of the two. From then on only its settings change anything.
  private func ask(_ result: @escaping FlutterResult) {
    let isFirst = SFSpeechRecognizer.authorizationStatus() == .notDetermined
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else { return Self.answer(result, false, isFirst: isFirst) }

      let isFirst = AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
      AVCaptureDevice.requestAccess(for: .audio) { Self.answer(result, $0, isFirst: isFirst) }
    }
  }

  private static func answer(_ result: @escaping FlutterResult, _ isAllowed: Bool, isFirst: Bool) {
    DispatchQueue.main.async { result(isAllowed ? "yes" : isFirst ? "no" : "never") }
  }

  private func openSettings() {
    #if os(macOS)
      let part = SFSpeechRecognizer.authorizationStatus() == .authorized ? "Microphone" : "SpeechRecognition"
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(part)")!)
    #else
      UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
    #endif
  }

  private func listen(_ result: @escaping FlutterResult) {
    hearing?.stop()
    // The system would send it to Apple where the device can no longer do it, whatever is asked for.
    guard let named, !named.stays || named.transcriber.supportsOnDeviceRecognition else {
      return result(FlutterError(code: "voice", message: "Nobody here can do that", details: nil))
    }

    let hearing = Hearing(
      named.transcriber, stays: named.stays,
      onText: { [weak self] in self?.channel.invokeMethod("text", arguments: $0) },
      onEnd: { [weak self] hearing, end in
        if self?.hearing === hearing {
          self?.hearing = nil
        }
        switch end {
        case .success(let texts): result(texts)
        case .failure(let error): result(FlutterError(code: "voice", message: "\(error)", details: nil))
        }
      })
    self.hearing = hearing
    hearing.begin()
  }
}

/// How long somebody takes before the first word, between two words, and altogether. Nobody but the app says when it is over.
private let patience = (begin: 6.0, pause: 1.4, whole: 20.0)

/// How long the last words may take to be understood.
private let afterthought = 3.0

/// No word was said, by its number among the errors of the system.
private let nothingSaid = 1110

private struct NoMicrophone: Error {}

/// One time of listening. It tells its end once, when the microphone is off and the sound is anybody's again.
private final class Hearing {
  private let transcriber: SFSpeechRecognizer
  private let onText: (String) -> Void
  private let onEnd: (Hearing, Result<[String], Error>) -> Void
  private let engine = AVAudioEngine()
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private var task: SFSpeechRecognitionTask?
  private var texts: [String] = []
  private var isFinished = false
  private var isOver = false
  /// What waits for the next word, and for the end of them all.
  private var pause: Timer?
  private var end: Timer?

  /// Asking for the sound can take a while, and the interface does not wait for it.
  private static let queue = DispatchQueue(label: "voice", qos: .userInitiated)

  init(
    _ transcriber: SFSpeechRecognizer, stays: Bool, onText: @escaping (String) -> Void,
    onEnd: @escaping (Hearing, Result<[String], Error>) -> Void
  ) {
    self.transcriber = transcriber
    self.onText = onText
    self.onEnd = onEnd
    request.shouldReportPartialResults = true
    request.taskHint = .search
    request.requiresOnDeviceRecognition = stays
  }

  func begin() {
    Self.queue.async { [self] in
      let opened = Result { try openSound() }
      DispatchQueue.main.async { [self] in
        guard !isOver else { return }

        do {
          try opened.get()
          try record()
        } catch {
          stop(.failure(error))
        }
      }
    }
  }

  private func openSound() throws {
    #if !os(macOS)
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement)
      try session.setActive(true)
    #endif
  }

  private func closeSound() {
    #if !os(macOS)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    #endif
  }

  private func record() throws {
    let format = engine.inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw NoMicrophone() }

    engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [request] sound, _ in request.append(sound) }
    engine.prepare()
    try engine.start()
    task = transcriber.recognitionTask(with: request) { [weak self] in self?.hear($0, $1) }
    waitForWord(patience.begin)
    end = Timer.scheduledTimer(withTimeInterval: patience.whole, repeats: false) { [weak self] _ in self?.finish() }
  }

  private func waitForWord(_ seconds: TimeInterval) {
    pause?.invalidate()
    pause = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish() }
  }

  private func hear(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
    guard !isOver else { return }

    if let result {
      texts = result.transcriptions.map(\.formattedString).filter { !$0.isEmpty }
      if result.isFinal {
        return stop(.success(texts))
      }

      if !isFinished {
        texts.first.map(onText)
        waitForWord(patience.pause)
      }
    }
    if let error {
      let isSilence = isFinished || (error as NSError).code == nothingSaid
      stop(isSilence || !texts.isEmpty ? .success(texts) : .failure(error))
    }
  }

  /// Nothing more is said. What was said still takes a moment to be understood.
  func finish() {
    guard !isFinished, !isOver else { return }

    isFinished = true
    closeMicrophone()
    request.endAudio()
    pause?.invalidate()
    pause = Timer.scheduledTimer(withTimeInterval: afterthought, repeats: false) { [weak self] _ in
      self.map { $0.stop(.success($0.texts)) }
    }
  }

  func stop() { stop(.success([])) }

  private func stop(_ result: Result<[String], Error>) {
    guard !isOver else { return }

    isOver = true
    pause?.invalidate()
    end?.invalidate()
    closeMicrophone()
    task?.cancel()
    Self.queue.async { [self] in
      closeSound()
      DispatchQueue.main.async { [self] in onEnd(self, result) }
    }
  }

  private func closeMicrophone() {
    if engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
  }
}
