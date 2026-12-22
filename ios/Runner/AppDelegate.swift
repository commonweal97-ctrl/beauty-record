import Flutter
import UIKit
import Firebase
import FirebaseMessaging
import AuthenticationServices

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var webauthnChannel: FlutterMethodChannel?
  private var currentChallenge: [String: Any]?
  private var currentChallengeType: String?
  private var pendingResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    FirebaseApp.configure()

    let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
    UNUserNotificationCenter.current().requestAuthorization(
      options: authOptions,
      completionHandler: { _, _ in }
    )

    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    Messaging.messaging().delegate = self

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.beautyrosha/webauthn",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    webauthnChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "register":
        self.handleRegister(call, result: result)
      case "login":
        self.handleLogin(call, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - WebAuthn register
  private func handleRegister(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let options = args["options"] as? [String: Any] else {
      result(FlutterError(code: "INVALID_ARGS", message: "options required", details: nil))
      return
    }
    currentChallenge = options
    currentChallengeType = "register"
    pendingResult = result

    guard let rp = options["rp"] as? [String: Any],
          let rpId = rp["id"] as? String,
          let user = options["user"] as? [String: Any],
          let userName = user["name"] as? String,
          let challenge = options["challenge"] as? String,
          let challengeData = Data(base64urlEncoded: challenge) else {
      result(FlutterError(code: "INVALID_OPTIONS", message: "Неполные options", details: nil))
      return
    }

    let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: rpId)
    let request = provider.createCredentialRegistrationRequest(
      challenge: challengeData,
      name: userName,
      userID: Data(userName.utf8)
    )
    let controller = ASAuthorizationController(authorizationRequests: [request])
    controller.delegate = self
    controller.presentationContextProvider = self
    controller.performRequests()
  }

  // MARK: - WebAuthn login
  private func handleLogin(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let options = args["options"] as? [String: Any] else {
      result(FlutterError(code: "INVALID_ARGS", message: "options required", details: nil))
      return
    }
    currentChallenge = options
    currentChallengeType = "login"
    pendingResult = result

    guard let rpId = options["rpId"] as? String,
          let challenge = options["challenge"] as? String,
          let challengeData = Data(base64urlEncoded: challenge) else {
      result(FlutterError(code: "INVALID_OPTIONS", message: "Неполные options", details: nil))
      return
    }

    let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: rpId)
    let request = provider.createCredentialAssertionRequest(challenge: challengeData)
    let controller = ASAuthorizationController(authorizationRequests: [request])
    controller.delegate = self
    controller.presentationContextProvider = self
    controller.performRequests()
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }
}

extension AppDelegate: ASAuthorizationControllerDelegate {
  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithAuthorization authorization: ASAuthorization
  ) {

    if let credential = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration {
      let response: [String: Any] = [
        "id": credential.credentialID.base64urlEncodedString(),
        "rawId": credential.credentialID.base64urlEncodedString(),
        "type": "public-key",
        "response": [
          "clientDataJSON": credential.rawClientDataJSON.base64urlEncodedString(),
          "attestationObject": credential.rawAttestationObject?.base64urlEncodedString() ?? ""
        ]
      ]
      pendingResult?(response)
      pendingResult = nil
    } else if let credential = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion {
      let response: [String: Any] = [
        "id": credential.credentialID.base64urlEncodedString(),
        "rawId": credential.credentialID.base64urlEncodedString(),
        "type": "public-key",
        "response": [
          "authenticatorData": credential.rawAuthenticatorData.base64urlEncodedString(),
          "signature": credential.signature.base64urlEncodedString(),
          "userHandle": credential.userID.base64urlEncodedString(),
          "clientDataJSON": credential.rawClientDataJSON.base64urlEncodedString()
        ]
      ]
      pendingResult?(response)
      pendingResult = nil
    }
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithError error: Error
  ) {
    pendingResult?(FlutterError(code: "WEBAUTHN_ERROR", message: error.localizedDescription, details: nil))
    pendingResult = nil
  }
}

extension AppDelegate: ASAuthorizationControllerPresentationContextProviding {
  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    return self.window ?? UIWindow()
  }
}

extension Data {
  init?(base64urlEncoded string: String) {
    var base64 = string.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    while base64.count % 4 != 0 { base64 += "=" }
    guard let data = Data(base64Encoded: base64) else { return nil }
    self = data
  }
  func base64urlEncodedString() -> String {
    return self.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

// MARK: - FCM + уведомления (восстановлено из оригинала)
extension AppDelegate {
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }
}

extension AppDelegate: MessagingDelegate {
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    if let token = fcmToken {
      UserDefaults.standard.set(token, forKey: "fcm_token")
    }
  }
}
