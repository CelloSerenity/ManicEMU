//
//  StikJITHostCoordinator.swift
//  ManicEmu
//
// SPDX-License-Identifier: AGPL-3.0-or-later

#if SIDE_LOAD
import UIKit
import Darwin

final class StikJITHostCoordinator {
    static let shared = StikJITHostCoordinator()
    private static let acquireToastID = "StikJITAcquire"

    private let readinessTimeout: TimeInterval = 60
    private let closeSessionTimeout: TimeInterval = 3
    private var activeLauncher: StikJITExtensionLauncher?
    private var activeHost: HostBridge?
    private var readinessPoll: Timer?
    private var attemptID = 0
    private var publishAcquireProgress = false
    /// `enableJIT` is in the universal.js `while (!detached)` loop (TXM), so brk still works.
    private var scriptSessionLive = false
    private var acquireBusy = false
    private var pendingAcquires: [(AcquireReason, (Bool, String?) -> Void)] = []
    private var activeRunner: StikJITRunnerXPCProtocol?
    /// NSExtension cannot be relaunched in the same turn as `_kill`.
    private var helperNeedsRelaunchDelay = false
    private var closingForRemount = false
    /// Whether a built-in debugger may still be attached to this process.
    private var builtInAttachedThisProcess = false
    private let helperRelaunchDelay: TimeInterval = 1.0
    private let untraceTimeout: TimeInterval = 2.0

    private init() {}

    /// Who is actually attached. `jitLaunchMode` is only the user's preferred method.
    enum ActiveDebugger {
        case none
        case builtIn
        case external
    }

    var isBuiltInSessionLive: Bool {
        scriptSessionLive && EntitlementChecker.isCurrentlyTraced
    }

    var isJITReady: Bool {
        guard LibretroCore.jitAvailable() else { return false }
        guard ProcessInfo.processInfo.hasTXM else { return true }
        guard EntitlementChecker.isCurrentlyTraced else {
            builtInAttachedThisProcess = false
            return false
        }
        return scriptSessionLive || (activeRunner == nil && !builtInAttachedThisProcess)
    }

    /// StikDebug (or another debugger) is attached, and it is not our helper.
    var isExternallyTraced: Bool {
        EntitlementChecker.isCurrentlyTraced && activeRunner == nil && !builtInAttachedThisProcess
    }

    var activeDebugger: ActiveDebugger {
        if isBuiltInSessionLive { return .builtIn }
        if isExternallyTraced { return .external }
        return .none
    }

    var activeDebuggerDisplayName: String {
        switch activeDebugger {
        case .builtIn:
            return R.string.localizable.jitMethodBuiltInDebugger()
        case .external:
            return R.string.localizable.jitMethodExternalDebugger()
        case .none:
            return R.string.localizable.jitDebuggerNotAttached()
        }
    }

    /// Game start: wait for an in-flight acquisition or remount a TXM debugger if needed.
    /// Legacy/PPL only need `CS_DEBUGGED`; TXM also needs a live script to handle `brk`.
    func acquireIfNeeded(game: Game, completion: @escaping (Bool) -> Void) {
        let jitOn = LibretroCore.jitAvailable()
        guard game.supportJit, game.jit, !game.safeMode, jitOn || acquireBusy else {
            completion(true)
            return
        }
        if !acquireBusy, isJITReady {
            completion(true)
            return
        }
        if !acquireBusy, !ProcessInfo.processInfo.hasTXM {
            completion(true)
            return
        }

        let finish: (Bool, String?) -> Void = { ok, message in
            self.publishAcquireProgress = false
            UIView.hideToast(identifier: Self.acquireToastID)
            if !ok, let message {
                UIView.makeToast(message: message)
            }
            completion(ok)
        }

        if acquireBusy {
            publishAcquireProgress = true
            showAcquireToast(R.string.localizable.enableJIT())
        }
        acquire(reason: .gameLaunch, completion: finish)
    }

    /// Settings "Enable JIT" — always close a live TXM script then remount.
    func acquireNow(completion: @escaping (Bool, String?) -> Void) {
        acquire(reason: .manual, completion: completion)
    }

    /// Cold start: attach built-in JIT when auto-enable is on (default on).
    /// Scene `connectionOptions` cannot tell icon tap from StikDebug `process_control`
    /// relaunch — both look like a normal launch. A debugger-started process is already
    /// `P_TRACED` and/or `CS_DEBUGGED` before our code runs (cannot tell StikDebug vs Xcode).
    func enableOnLaunchIfNeeded() {
        guard StikJITManager.shared.jitLaunchMode == .builtInDebugger else { return }
        guard Settings.defalut.getExtraBool(key: ExtraKey.autoEnableJITOnLaunch.rawValue) ?? true else { return }
        guard StikJITManager.shared.isBuiltInAvailable, StikJITManager.shared.hasPairingFile else { return }
        if isJITReady || isExternallyTraced { return }
        acquireNow { ok, message in
            if ok {
                UIView.makeToast(message: R.string.localizable.enableJITSuccess())
            } else if let message, !message.isEmpty {
                UIView.makeToast(message: message)
            }
        }
    }

    /// Game exit / cores that send CMD_DETACH: close then remount so the next launch can brk.
    func reacquireAfterDetach() {
        acquire(reason: .reattach, completion: { _, _ in })
    }

    func prepareDevice(progress: @escaping (String) -> Void, completion: @escaping (Bool, String?) -> Void) {
        guard #available(iOS 17.4, tvOS 17.4, *) else {
            completion(false, R.string.localizable.jitRequiresiOS174())
            return
        }
        guard StikJITManager.shared.isBuiltInAvailable else {
            completion(false, R.string.localizable.jitLiveContainerUnavailable())
            return
        }
        guard EntitlementChecker.hasGetTaskAllow else {
            completion(false, R.string.localizable.jitGetTaskAllowMissing())
            return
        }
        guard let pairingData = pairingData() else {
            completion(false, R.string.localizable.jitPairingRequired())
            return
        }

        startHelper { runner, finish in
            self.activeHost?.onPreparationProgress = { stage, _, detail in
                DispatchQueue.main.async {
                    progress(detail ?? stage)
                }
            }
            self.activeHost?.onPreparationFinished = { readiness, reason, _ in
                DispatchQueue.main.async {
                    let hinted = reason.map(Self.troubleshootingHint)
                    switch readiness {
                    case "ready":
                        StikJITManager.shared.updateReadiness(status: R.string.localizable.jitPrepareReady(), reason: nil)
                        finish()
                        completion(true, nil)
                    case "unreachable":
                        StikJITManager.shared.updateReadiness(status: R.string.localizable.jitPrepareUnreachable(), reason: hinted)
                        finish()
                        completion(false, StikJITManager.shared.preparationFailureReason)
                    default:
                        StikJITManager.shared.updateReadiness(status: R.string.localizable.jitPrepareNotReady(), reason: hinted)
                        finish()
                        completion(false, StikJITManager.shared.preparationFailureReason)
                    }
                }
            }
            runner.prepareDevice(pairingData: pairingData)
        } failure: { error in
            StikJITManager.shared.updateReadiness(status: R.string.localizable.jitPrepareNotReady(), reason: error)
            completion(false, error)
        }
    }

    func resetCachedDDI(completion: @escaping (Bool, String?) -> Void) {
        guard #available(iOS 17.4, tvOS 17.4, *) else {
            completion(false, R.string.localizable.jitRequiresiOS174())
            return
        }
        guard StikJITManager.shared.isBuiltInAvailable else {
            completion(false, R.string.localizable.jitLiveContainerUnavailable())
            return
        }
        startHelper { runner, finish in
            self.activeHost?.onResetFinished = { ok, error in
                DispatchQueue.main.async {
                    if ok {
                        StikJITManager.shared.invalidateReadiness()
                    }
                    finish()
                    completion(ok, error)
                }
            }
            runner.resetCachedDDI()
        } failure: { error in
            completion(false, error)
        }
    }

    func openExternalDebugger(completion: ((Bool) -> Void)? = nil) {
        guard let bundleID = Bundle.main.bundleIdentifier else {
            completion?(false)
            return
        }
        let url = R.URLs.EnableJITUrl(scheme: "stikdebug", bundleID: bundleID, pid: getpid(), needsScript: ProcessInfo.processInfo.hasTXM)
        UIApplication.shared.open(url, options: [:]) { success in
            if success {
                self.builtInAttachedThisProcess = false
                completion?(true)
            } else {
                let legacyURL = R.URLs.EnableJITUrl(scheme: "stikjit", bundleID: bundleID, pid: nil, needsScript: true)
                UIApplication.shared.open(legacyURL, options: [:]) { success in
                    if success {
                        self.builtInAttachedThisProcess = false
                    }
                    completion?(success)
                }
            }
        }
    }

    // MARK: - Private

    private enum AcquireReason {
        case gameLaunch
        case manual
        case reattach
    }

    private func acquire(reason: AcquireReason, completion: @escaping (Bool, String?) -> Void) {
        pendingAcquires.append((reason, completion))
        startNextAcquire()
    }

    private func startNextAcquire() {
        guard !acquireBusy, let job = pendingAcquires.first else { return }
        pendingAcquires.removeFirst()
        acquireBusy = true
        performAcquire(reason: job.0) { [weak self] ok, message in
            job.1(ok, message)
            // Let a same-turn jitFinished/onFinished run first so it cannot kill the next helper.
            DispatchQueue.main.async {
                self?.acquireBusy = false
                self?.startNextAcquire()
            }
        }
    }

    private func performAcquire(reason: AcquireReason, completion: @escaping (Bool, String?) -> Void) {
        let mode = StikJITManager.shared.jitLaunchMode

        if reason == .gameLaunch, isJITReady {
            completion(true, nil)
            return
        }
        if mode == .externalDebugger {
            if reason != .manual, isJITReady {
                completion(true, nil)
                return
            }
            openExternalDebugger { success in
                if success {
                    self.waitForReadiness(needsExternalDebugger: ProcessInfo.processInfo.hasTXM, completion: completion)
                } else {
                    completion(false, R.string.localizable.notInstall("StikDebug"))
                }
            }
            return
        }

        // A second vAttach while debugserver is already attached makes universal.js
        // spin on `c` with no T-packet (Failed to extract registers forever).
        if isExternallyTraced {
            if reason == .manual {
                completion(false, R.string.localizable.jitExternalDebuggerAttached())
            } else {
                let ready = isJITReady
                completion(ready, ready ? nil : R.string.localizable.jitEnvironmentExpired())
            }
            return
        }

        if reason == .gameLaunch {
            publishAcquireProgress = true
            showAcquireToast(R.string.localizable.enableJIT())
        } else {
            publishAcquireProgress = false
        }

        guard EntitlementChecker.hasGetTaskAllow else {
            completion(false, R.string.localizable.jitGetTaskAllowMissing())
            return
        }

        closeLiveScriptSession { [weak self] in
            self?.startEnableJIT(completion: completion)
        }
    }

    /// If universal.js is still in `while (!detached)`, send CMD_DETACH first.
    /// On success keep the helper — killing it and relaunching immediately yields
    /// "Couldn't communicate with a helper application".
    private func closeLiveScriptSession(completion: @escaping () -> Void) {
        guard isBuiltInSessionLive, activeLauncher != nil, ProcessInfo.processInfo.hasTXM else {
            invalidateHelper()
            completion()
            return
        }

        Log.debug("[StikJIT] sending CMD_DETACH before remount")
        closingForRemount = true
        var closed = false
        let finish = { [weak self] (keepHelper: Bool) in
            guard let self, !closed else { return }
            closed = true
            self.scriptSessionLive = false
            self.closingForRemount = false
            if keepHelper {
                self.waitUntilNotTraced(completion: completion)
            } else {
                Log.debug("[StikJIT] CMD_DETACH timed out, dropping helper")
                self.invalidateHelper()
                completion()
            }
        }

        activeHost?.onFinished = { _, _ in
            DispatchQueue.main.async { finish(true) }
        }
        JIT26BreakpointHandler()
        DispatchQueue.global(qos: .userInitiated).async {
            JIT26Detach()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + closeSessionTimeout) {
            finish(false)
        }
    }

    private func waitUntilNotTraced(completion: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(untraceTimeout)
        func tick() {
            if !EntitlementChecker.isCurrentlyTraced || Date() >= deadline {
                completion()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: tick)
        }
        tick()
    }

    private func startEnableJIT(completion: @escaping (Bool, String?) -> Void) {
        guard #available(iOS 17.4, tvOS 17.4, *) else {
            completion(false, R.string.localizable.jitRequiresiOS174())
            return
        }
        guard StikJITManager.shared.isBuiltInAvailable else {
            completion(false, R.string.localizable.jitLiveContainerUnavailable())
            return
        }
        guard let pairingData = pairingData() else {
            completion(false, R.string.localizable.jitPairingRequired())
            return
        }
        if EntitlementChecker.isCurrentlyTraced {
            completion(false, R.string.localizable.jitExternalDebuggerAttached())
            return
        }

        attemptID += 1
        let thisAttempt = attemptID
        let targetPID = Int32(getpid())
        let forceScript = StikJITManager.shared.shouldForceScript
        var scriptAttachConfirmed = false
        var didComplete = false
        let completeOnce: (Bool, String?) -> Void = { [weak self] ok, message in
            guard let self, thisAttempt == self.attemptID, !didComplete else { return }
            didComplete = true
            self.readinessPoll?.invalidate()
            self.readinessPoll = nil
            if !ok {
                self.invalidateHelper()
            }
            completion(ok, message)
        }

        let run: (StikJITRunnerXPCProtocol) -> Void = { [weak self] runner in
            guard let self, thisAttempt == self.attemptID, !didComplete, let host = self.activeHost else { return }
            self.activeRunner = runner
            host.onLog = { [weak self, weak host] line in
                Log.debug("[StikJIT] \(line)")
                DispatchQueue.main.async {
                    guard let self, let host, self.activeHost === host, thisAttempt == self.attemptID else { return }
                    if !didComplete, line.hasPrefix("attach_response = ") {
                        let response = line.dropFirst("attach_response = ".count)
                        // A GDB stop reply confirms attach; an E reply or empty response does not.
                        guard (response.first == "T" || response.first == "S"),
                              response.count >= 3,
                              UInt8(response.dropFirst().prefix(2), radix: 16) != nil else {
                            completeOnce(false, R.string.localizable.jitPrepareNotReady())
                            return
                        }
                        scriptAttachConfirmed = true
                        self.builtInAttachedThisProcess = true
                    } else if !didComplete, line == "Handling signal 1", scriptAttachConfirmed {
                        self.waitForReadiness(needsExternalDebugger: true) { ok, message in
                            guard thisAttempt == self.attemptID, !didComplete else { return }
                            self.scriptSessionLive = ok
                            self.builtInAttachedThisProcess = true
                            completeOnce(ok, message)
                        }
                    }
                    guard self.publishAcquireProgress else { return }
                    self.showAcquireToast(line)
                }
            }
            host.onFinished = { [weak self, weak host] ok, message in
                DispatchQueue.main.async {
                    guard let self, let host, self.activeHost === host, thisAttempt == self.attemptID else { return }
                    self.scriptSessionLive = false
                    if didComplete {
                        // TXM: script exited on DETACH after we already completed; drop idle helper.
                        self.invalidateHelper()
                        return
                    }
                    if ok, !forceScript, !scriptAttachConfirmed, LibretroCore.jitAvailable() {
                        self.builtInAttachedThisProcess = true
                        self.invalidateHelper()
                        completeOnce(true, nil)
                        return
                    }
                    let detail = (message?.isEmpty == false)
                        ? Self.troubleshootingHint(message!)
                        : R.string.localizable.jitPrepareNotReady()
                    completeOnce(false, detail)
                }
            }
            runner.enableJIT(forParentPID: targetPID, pairingData: pairingData, forceScript: forceScript)
        }

        let launchHelper = { [weak self] in
            guard let self, thisAttempt == self.attemptID, !didComplete else { return }
            self.startHelper(keepUntilJITFinished: true) { runner, _ in
                run(runner)
            } failure: { error in
                completeOnce(false, Self.troubleshootingHint(error))
            }
        }

        if let runner = activeRunner, activeLauncher != nil {
            run(runner)
        } else if helperNeedsRelaunchDelay {
            helperNeedsRelaunchDelay = false
            DispatchQueue.main.asyncAfter(deadline: .now() + helperRelaunchDelay, execute: launchHelper)
        } else {
            launchHelper()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + readinessTimeout) { [weak self] in
            guard let self, thisAttempt == self.attemptID, !didComplete else { return }
            completeOnce(false, R.string.localizable.jitAcquireTimeout())
        }
    }

    private func waitForReadiness(needsExternalDebugger: Bool = false, completion: @escaping (Bool, String?) -> Void) {
        func isReady() -> Bool {
            LibretroCore.jitAvailable() && (!needsExternalDebugger || EntitlementChecker.isCurrentlyTraced)
        }
        if isReady() {
            completion(true, nil)
            return
        }

        readinessPoll?.invalidate()
        let deadline = Date().addingTimeInterval(readinessTimeout)
        readinessPoll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            if isReady() {
                timer.invalidate()
                self?.readinessPoll = nil
                completion(true, nil)
            } else if Date() > deadline {
                timer.invalidate()
                self?.readinessPoll = nil
                completion(false, R.string.localizable.jitAcquireTimeout())
            }
        }
        if let poll = readinessPoll {
            RunLoop.main.add(poll, forMode: .common)
        }
    }

    private func pairingData() -> Data? {
        guard let url = StikJITManager.shared.currentPairingFileURL() else { return nil }
        return try? Data(contentsOf: url)
    }

    private func startHelper(
        keepUntilJITFinished: Bool = false,
        request: @escaping (StikJITRunnerXPCProtocol, @escaping () -> Void) -> Void,
        failure: @escaping (String) -> Void
    ) {
        if !keepUntilJITFinished, activeLauncher != nil {
            failure("Another StikJIT operation is already in progress.")
            return
        }
        let killedExisting = activeLauncher != nil
        invalidateHelper()

        let create = { [weak self] in
            guard let self else { return }
            let host = HostBridge()
            let launcher = StikJITExtensionLauncher(host: host)
            self.activeHost = host
            self.activeLauncher = launcher
            launcher.onSessionInterrupted = { [weak self, weak launcher] in
                DispatchQueue.main.async {
                    guard let self, let launcher, self.activeLauncher === launcher else { return }
                    self.invalidateHelper()
                    failure(R.string.localizable.jitEnvironmentExpired())
                }
            }

            let finish: () -> Void = { [weak self] in
                self?.invalidateHelper()
            }

            if keepUntilJITFinished {
                host.onLog = { [weak self] line in
                    Log.debug("[StikJIT] \(line)")
                    DispatchQueue.main.async {
                        guard let self, self.publishAcquireProgress else { return }
                        self.showAcquireToast(line)
                    }
                }
            }

            launcher.launch { _, runner, error in
                DispatchQueue.main.async {
                    guard self.activeLauncher === launcher else { return }
                    if let error {
                        finish()
                        var message = Self.troubleshootingHint(error.localizedDescription)
                        if StikJITManager.shared.isRunningInLiveContainer {
                            message += "\n\n" + R.string.localizable.jitLiveContainerUnavailable()
                        }
                        failure(message)
                        return
                    }
                    guard let runner else {
                        finish()
                        failure("Could not create the StikJIT runner proxy.")
                        return
                    }
                    request(runner, finish)
                }
            }
        }

        if killedExisting || helperNeedsRelaunchDelay {
            helperNeedsRelaunchDelay = false
            DispatchQueue.main.asyncAfter(deadline: .now() + helperRelaunchDelay, execute: create)
        } else {
            create()
        }
    }

    private func showAcquireToast(_ message: String) {
        UIView.makeToast(message: message, isRemovable: false, identifier: Self.acquireToastID)
    }

    private func invalidateHelper() {
        if activeLauncher != nil {
            helperNeedsRelaunchDelay = true
        }
        scriptSessionLive = false
        activeRunner = nil
        readinessPoll?.invalidate()
        readinessPoll = nil
        activeLauncher?.invalidate()
        activeLauncher = nil
        activeHost = nil
    }

    private static func troubleshootingHint(_ message: String) -> String {
        if message.contains("Timed out connecting to 10.7.0.1:49152") {
            return "\(message) Make sure LocalDevVPN is connected and either a Wi-Fi network is connected or Airplane Mode is enabled."
        }
        if message.contains("Connection refused") {
            return "\(message) Reboot your device, then try again."
        }
        return message
    }
}

private final class HostBridge: NSObject, StikJITHostXPCProtocol {
    var onPreparationProgress: ((String, Double, String?) -> Void)?
    var onPreparationFinished: ((String, String?, NSNumber?) -> Void)?
    var onResetFinished: ((Bool, String?) -> Void)?
    var onLog: ((String) -> Void)?
    var onFinished: ((Bool, String?) -> Void)?

    func preparationProgress(_ stage: String, fraction: Double, detail: String?) {
        onPreparationProgress?(stage, fraction, detail)
    }

    func preparationFinished(_ readiness: String, reason: String?, txmPresent: NSNumber?) {
        onPreparationFinished?(readiness, reason, txmPresent)
    }

    func ddiResetFinished(_ ok: Bool, error: String?) {
        onResetFinished?(ok, error)
    }

    func jitLog(_ line: String) {
        onLog?(line)
    }

    func jitFinished(_ ok: Bool, error: String?) {
        onFinished?(ok, error)
    }
}
#endif
