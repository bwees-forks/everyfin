import UIKit

/// Lets Back lead out of the app. tvOS does that by itself, with a press that nothing in the app has taken. Flutter takes
/// every one with a gesture, and cannot hand it on afterwards. So that gesture is off where the next one leads out.
final class WayOut: NSObject {
  /// Whether the next Back leads out of the app. As long as there is no page, nothing else can come of it.
  var isOpen = true { didSet { renew() } }
  private let gestures: [UIGestureRecognizer]

  init(of pages: UIView) {
    let back = [UIPress.PressType.menu.rawValue as NSNumber]
    gestures = (pages.gestureRecognizers ?? []).filter { $0.allowedPressTypes == back }
    super.init()
    for gesture in gestures {
      gesture.addTarget(self, action: #selector(onPress))
    }
    renew()
  }

  /// Not at once, because Flutter may still have to hear of the same press.
  @objc private func onPress() {
    DispatchQueue.main.async { [weak self] in self?.renew() }
  }

  /// A press that Flutter has the beginning of stays with it, whatever opens or closes meanwhile.
  private func renew() {
    for gesture in gestures where ![.began, .changed].contains(gesture.state) {
      gesture.isEnabled = !isOpen
    }
  }
}
