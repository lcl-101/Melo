import AppKit
import Combine
import Foundation
import MeloCore
import QuartzCore

@MainActor
final class SpotifyMonitor: ObservableObject {
    @Published private(set) var currentTrack: TrackInfo?
    @Published private(set) var playbackState: PlaybackState = .stopped
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var isSpotifyRunning: Bool = false
    @Published private(set) var automationPermissionDenied: Bool = false

    private let scriptQueue = DispatchQueue(label: "com.melo.lyrics.spotify", qos: .userInitiated)
    private var pollTimer: Timer?
    private var interpolationTimer: Timer?
    private var distributedObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []

    private var lastPolledPosition: TimeInterval = 0
    private var lastPollWallTime: CFTimeInterval = 0
    private var isPolling = false

    private let spotifyBundleID = "com.spotify.client"

    private nonisolated static let pollScriptSource = """
    tell application "Spotify"
        set pState to "stopped"
        if player state is playing then
            set pState to "playing"
        else if player state is paused then
            set pState to "paused"
        end if
        set pPos to (player position as string)
        if pState is "stopped" then
            return {pState, pPos, "", "", "", "", "0", ""}
        end if
        try
            set t to current track
            set tId to (id of t as string)
            set tName to (name of t as string)
            set tArtist to (artist of t as string)
            set tAlbum to (album of t as string)
            set tDur to (duration of t as string)
            set tArt to ""
            try
                set tArt to (artwork url of t as string)
            end try
            return {pState, pPos, tId, tName, tArtist, tAlbum, tDur, tArt}
        on error
            return {pState, pPos, "", "", "", "", "0", ""}
        end try
    end tell
    """

    init() {}

    func start() {
        stop()
        checkRunningState()
        pollNow()

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollNow()
            }
        }

        interpolationTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickInterpolation()
            }
        }

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollNow()
            }
        }

        let nc = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "com.spotify.client" else { return }
                Task { @MainActor [weak self] in
                    self?.isSpotifyRunning = true
                    self?.pollNow()
                }
            }
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "com.spotify.client" else { return }
                Task { @MainActor [weak self] in
                    self?.handleSpotifyTerminated()
                }
            }
        )
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        interpolationTimer?.invalidate()
        interpolationTimer = nil
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
        let nc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            nc.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    func playPause() {
        runCommand("tell application \"Spotify\" to playpause")
    }

    func nextTrack() {
        runCommand("tell application \"Spotify\" to next track")
    }

    func previousTrack() {
        runCommand("tell application \"Spotify\" to previous track")
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, seconds)
        lastPolledPosition = clamped
        lastPollWallTime = CACurrentMediaTime()
        position = clamped
        runCommand(String(format: "tell application \"Spotify\" to set player position to %.2f", clamped))
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func runCommand(_ source: String) {
        guard isSpotifyCurrentlyRunning() else { return }
        scriptQueue.async { [weak self] in
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: source)
            script?.executeAndReturnError(&errorInfo)
            let denied = (errorInfo?[NSAppleScript.errorNumber] as? Int) == -1743
            Task { @MainActor [weak self] in
                if denied {
                    self?.automationPermissionDenied = true
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.pollNow()
            }
        }
    }

    private func isSpotifyCurrentlyRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == spotifyBundleID }
    }

    private func checkRunningState() {
        isSpotifyRunning = isSpotifyCurrentlyRunning()
    }

    private func handleSpotifyTerminated() {
        isSpotifyRunning = false
        playbackState = .stopped
        currentTrack = nil
        position = 0
        lastPolledPosition = 0
    }

    func pollNow() {
        let running = isSpotifyCurrentlyRunning()
        if isSpotifyRunning != running {
            isSpotifyRunning = running
        }
        guard running else {
            if playbackState != .stopped || currentTrack != nil {
                handleSpotifyTerminated()
            }
            return
        }
        guard !isPolling else { return }
        isPolling = true

        scriptQueue.async { [weak self] in
            let pollStart = CACurrentMediaTime()
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: Self.pollScriptSource)
            let descriptor = script?.executeAndReturnError(&errorInfo)

            if let errorInfo {
                let errNum = errorInfo[NSAppleScript.errorNumber] as? Int
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isPolling = false
                    if errNum == -1743 {
                        self.automationPermissionDenied = true
                    }
                }
                return
            }

            let stateStr = descriptor?.atIndex(1)?.stringValue ?? "stopped"
            let posStr = descriptor?.atIndex(2)?.stringValue ?? "0"
            let trackId = descriptor?.atIndex(3)?.stringValue ?? ""
            let trackName = descriptor?.atIndex(4)?.stringValue ?? ""
            let artist = descriptor?.atIndex(5)?.stringValue ?? ""
            let album = descriptor?.atIndex(6)?.stringValue ?? ""
            let durStr = descriptor?.atIndex(7)?.stringValue ?? "0"
            let artStr = descriptor?.atIndex(8)?.stringValue ?? ""

            let parsedPos = Self.parseDouble(posStr)
            let rawDuration = Self.parseDouble(durStr)
            let normalizedDuration = rawDuration > 10000.0 ? (rawDuration / 1000.0) : rawDuration

            let state: PlaybackState
            switch stateStr {
            case "playing": state = .playing
            case "paused": state = .paused
            default: state = .stopped
            }

            let track: TrackInfo? = trackName.isEmpty
                ? nil
                : TrackInfo(
                    id: trackId,
                    name: trackName,
                    artist: artist,
                    album: album,
                    duration: normalizedDuration,
                    artworkURL: artStr.isEmpty ? nil : artStr
                )

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPolling = false
                if self.automationPermissionDenied {
                    self.automationPermissionDenied = false
                }

                let trackChanged = self.currentTrack?.id != track?.id || self.currentTrack?.name != track?.name
                if self.currentTrack != track {
                    self.currentTrack = track
                }
                if self.playbackState != state {
                    self.playbackState = state
                }

                let now = CACurrentMediaTime()
                let elapsedDuringScript = max(0, now - pollStart)
                let adjustedPos = state == .playing ? parsedPos + elapsedDuringScript * 0.5 : parsedPos

                if trackChanged || abs(adjustedPos - self.position) > 0.35 || state != .playing {
                    self.position = adjustedPos
                }
                self.lastPolledPosition = adjustedPos
                self.lastPollWallTime = now
            }
        }
    }

    private func tickInterpolation() {
        guard isSpotifyRunning, playbackState == .playing, lastPollWallTime > 0 else { return }
        let elapsed = CACurrentMediaTime() - lastPollWallTime
        let nextPos = lastPolledPosition + elapsed
        if let duration = currentTrack?.duration, duration > 0 {
            position = min(nextPos, duration)
        } else {
            position = nextPos
        }
    }

    private nonisolated static func parseDouble(_ raw: String) -> Double {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }
}
