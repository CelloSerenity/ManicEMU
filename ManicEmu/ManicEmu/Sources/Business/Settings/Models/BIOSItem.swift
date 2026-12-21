//
//  BIOSItem.swift
//  ManicEmu
//
//  Created by Daiuno on 2025/7/13.
//  Copyright © 2025 Manic EMU. All rights reserved.
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

struct BIOSItem {
    var fileName: String
    var imported: Bool
    var desc: String
    var required: Bool

    static func runtimePath(fileName: String, gameType: GameType) -> String {
        if gameType == .dc {
            return R.Path.Flycast.appendingPathComponent("dc/\(fileName)")
        } else if gameType == .c64 {
            return R.Path.System.appendingPathComponent("vice/\(fileName)")
        }
        return R.Path.System.appendingPathComponent(fileName)
    }

    static func isInstalled(fileName: String, at path: String) -> Bool {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: path) { return true }
        let backup = R.Path.BIOS.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: backup) else { return false }
        do {
            try FileManager.safeCopyItem(at: URL(fileURLWithPath: backup), to: URL(fileURLWithPath: path))
        } catch {
            Log.debug("BIOS restore failed: \(error)")
        }
        return fileManager.fileExists(atPath: path)
    }

    static func install(at source: URL, fileName: String, gameType: GameType) throws {
        let backup = URL(fileURLWithPath: R.Path.BIOS.appendingPathComponent(fileName))
        let destination = URL(fileURLWithPath: runtimePath(fileName: fileName, gameType: gameType))
        try copy(at: source, to: backup)
        try copy(at: backup, to: destination)
    }

    static func copy(at source: URL, to destination: URL) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let staging = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.safeRemoveItem(at: staging) }
        try FileManager.safeCopyItem(at: source, to: staging)
        // Replace the old BIOS only after the selected file has been copied successfully.
        if rename(staging.path, destination.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}
