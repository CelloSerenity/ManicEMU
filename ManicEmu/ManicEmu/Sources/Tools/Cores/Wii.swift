//
//  Wii.swift
//  ManicEmu
//
//  Created by Daiuno on 2026/8/20.
//  Copyright © 2026 Manic EMU. All rights reserved.
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import AVFoundation
import CommonCrypto
import CryptoKit

extension GameType {
    static let wii = GameType("public.aoshuang.game.wii")
}

@objc enum WiiGameInput: Int, Input, CaseIterable {
    case a
    case b
    case x
    case y
    case start
    case select
    case up
    case down
    case left
    case right
    case l1
    case r1
    case l2
    case r2
    case l3
    case r3
    case leftThumbstickUp
    case leftThumbstickDown
    case leftThumbstickLeft
    case leftThumbstickRight
    case rightThumbstickUp
    case rightThumbstickDown
    case rightThumbstickLeft
    case rightThumbstickRight
    case c
    case z

    case flex
    case menu

    var type: InputType {
        return .game(.wii)
    }
    
    var isContinuous: Bool {
        switch self
        {
        case .leftThumbstickUp, .leftThumbstickDown, .leftThumbstickLeft, .leftThumbstickRight: return true
        case .rightThumbstickUp, .rightThumbstickDown, .rightThumbstickLeft, .rightThumbstickRight: return true
        default: return false
        }
    }
    
    init?(stringValue: String) {
        if stringValue == "a" { self = .a}
        else if stringValue == "b" { self = .b}
        else if stringValue == "x" { self = .x}
        else if stringValue == "y" { self = .y}
        else if stringValue == "start" { self = .start}
        else if stringValue == "select" { self = .select}
        else if stringValue == "up" { self = .up}
        else if stringValue == "down" { self = .down}
        else if stringValue == "left" { self = .left}
        else if stringValue == "right" { self = .right}
        else if stringValue == "l1" { self = .l1}
        else if stringValue == "r1" { self = .r1}
        else if stringValue == "l2" { self = .l2}
        else if stringValue == "r2" { self = .r2}
        else if stringValue == "l3" { self = .l3}
        else if stringValue == "r3" { self = .r3}
        else if stringValue == "leftThumbstickUp" { self = .leftThumbstickUp}
        else if stringValue == "leftThumbstickDown" { self = .leftThumbstickDown}
        else if stringValue == "leftThumbstickLeft" { self = .leftThumbstickLeft}
        else if stringValue == "leftThumbstickRight" { self = .leftThumbstickRight}
        else if stringValue == "rightThumbstickUp" { self = .rightThumbstickUp}
        else if stringValue == "rightThumbstickDown" { self = .rightThumbstickDown}
        else if stringValue == "rightThumbstickLeft" { self = .rightThumbstickLeft}
        else if stringValue == "rightThumbstickRight" { self = .rightThumbstickRight}
        else if stringValue == "c" { self = .c}
        else if stringValue == "z" { self = .z}
        else { return nil }
    }
}

struct Wii: DeltaCoreProtocol {
    static let core = Wii()
    
    var name: String { "Wii" }
    var identifier: String { "com.aoshuang.WiiCore" }
    
    var gameType: GameType { GameType.wii }
    var gameInputType: Input.Type { WiiGameInput.self }
    var allInputs: [Input] { WiiGameInput.allCases }
    var gameSaveFileExtension: String { "srm" }
        
    let videoFormat = VideoFormat(format: .bitmap(.rgb565), dimensions: CGSize(width: 640, height: 480))
    
    var supportedCheatFormats: Set<CheatFormat> {
        let actionReplay = CheatFormat(name: "Action Replay",
                                       format: "XXXXXXXX YYYYYYYY",
                                       type: .actionReplay)
        let gecko = CheatFormat(name: "Gecko",
                                format: "XXXXXXXX YYYYYYYY",
                                type: .Gecko)
        return [actionReplay, gecko]
    }
    
    var emulatorBridge: EmulatorBridging { WiiEmulatorBridge.shared }
    
    private init() {}
}


class WiiEmulatorBridge : EmulatorBridgeBase {
    static let shared = WiiEmulatorBridge()

    /// One stick vector per controller player index (0...3).
    private static let portCount = 4
    private var leftThumbstickPositions = [CGPoint](repeating: .zero, count: WiiEmulatorBridge.portCount)
    private var rightThumbstickPositions = [CGPoint](repeating: .zero, count: WiiEmulatorBridge.portCount)
    
    var controllerType: LibretroWiiController = .classicPro

    override func activateInput(_ input: Int, value: Double, playerIndex: Int) {
        guard playerIndex >= 0, playerIndex < Self.portCount else { return }
        if input == WiiGameInput.leftThumbstickUp || input == WiiGameInput.leftThumbstickDown {
            leftThumbstickPositions[playerIndex].y = input == WiiGameInput.leftThumbstickUp ? value : -value
            LibretroCore.sharedInstance().moveStick(true, x: leftThumbstickPositions[playerIndex].x, y: leftThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.leftThumbstickLeft || input == WiiGameInput.leftThumbstickRight {
            leftThumbstickPositions[playerIndex].x = input == WiiGameInput.leftThumbstickRight ? value : -value
            LibretroCore.sharedInstance().moveStick(true, x: leftThumbstickPositions[playerIndex].x, y: leftThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.rightThumbstickUp || input == WiiGameInput.rightThumbstickDown {
            rightThumbstickPositions[playerIndex].y = input == WiiGameInput.rightThumbstickUp ? value : -value
            LibretroCore.sharedInstance().moveStick(false, x: rightThumbstickPositions[playerIndex].x, y: rightThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.rightThumbstickLeft || input == WiiGameInput.rightThumbstickRight {
            rightThumbstickPositions[playerIndex].x = input == WiiGameInput.rightThumbstickRight ? value : -value
            LibretroCore.sharedInstance().moveStick(false, x: rightThumbstickPositions[playerIndex].x, y: rightThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else {
            if let gameInput = WiiGameInput(rawValue: input),
                let libretroButton = gameInputToCoreInput(gameInput: gameInput) {
#if DEBUG
Log.debug("🎮 \(objectInfo(self)) 点击了:\(gameInput)")
#endif
                LibretroCore.sharedInstance().press(libretroButton, playerIndex: UInt32(playerIndex))
            }
        }
    }
    
    func gameInputToCoreInput(gameInput: WiiGameInput) -> LibretroButton? {
        switch controllerType {
        case .wiimote, .wiimoteMotionPlus:
            if gameInput == .a { return .A }
            else if gameInput == .b { return .B }
            else if gameInput == .x { return .Y }
            else if gameInput == .y { return .X }
            else if gameInput == .start { return .start }
            else if gameInput == .select { return .select }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .c { return .R2 } //shake
            else if gameInput == .z { return .R3 } //home
            
        case .wiimoteSideways, .wiimoteMotionPlusSideways:
            if gameInput == .a { return .X }
            else if gameInput == .b { return .Y }
            else if gameInput == .x { return .A }
            else if gameInput == .y { return .B }
            else if gameInput == .start { return .start }
            else if gameInput == .select { return .select }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .c { return .R2 } //shake
            else if gameInput == .z { return .R3 } //home
            
        case .wiimoteNunchuk, .wiimoteMotionPlusNunchuk:
            if gameInput == .a { return .A }
            else if gameInput == .b { return .B }
            else if gameInput == .x { return .select }
            else if gameInput == .y { return .start }
            else if gameInput == .start { return .L1 }
            else if gameInput == .select { return .R1 }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .c { return .X }
            else if gameInput == .z { return .Y }
            else if gameInput == .l2 { return .L2 } //Shake Nunchuk
            else if gameInput == .r2 { return .R2 } //Shake Wiimote
            else if gameInput == .r3 { return .R3 } //home
            
        case .classic, .wiimoteMotionPlusClassic:
            if gameInput == .a { return .A }
            else if gameInput == .b { return .B }
            else if gameInput == .x { return .X }
            else if gameInput == .y { return .Y }
            else if gameInput == .start { return .start }
            else if gameInput == .select { return .select }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .l1 { return .L2 }
            else if gameInput == .r1 { return .R2 }
            else if gameInput == .l2 { return .L1 }
            else if gameInput == .r2 { return .R1 }
            else if gameInput == .l3 { return .L3 }
            else if gameInput == .r3 { return .R3 }
            
        case .classicPro, .wiimoteMotionPlusClassicPro:
            if gameInput == .a { return .A }
            else if gameInput == .b { return .B }
            else if gameInput == .x { return .X }
            else if gameInput == .y { return .Y }
            else if gameInput == .start { return .start }
            else if gameInput == .select { return .select }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .l1 { return .L1 }
            else if gameInput == .r1 { return .R1 }
            else if gameInput == .l2 { return .L2 }
            else if gameInput == .r2 { return .R2 }
            else if gameInput == .l3 { return .L3 }
            else if gameInput == .r3 { return .R3 }
            
        case .gameCube:
            if gameInput == .a { return .A }
            else if gameInput == .b { return .B }
            else if gameInput == .x { return .X }
            else if gameInput == .y { return .Y }
            else if gameInput == .start { return .start }
            else if gameInput == .select { return nil }
            else if gameInput == .up { return .up }
            else if gameInput == .down { return .down }
            else if gameInput == .left { return .left }
            else if gameInput == .right { return .right }
            else if gameInput == .l1 { return .L2 }
            else if gameInput == .r1 { return .R2 }
            else if gameInput == .l2 { return .R1 }
            else if gameInput == .r2 { return .R1 }
            else if gameInput == .l3 { return .L3 }
            else if gameInput == .r3 { return .R3 }
            
        default:
            break
        }
        
        if gameInput == .a { return .A }
        else if gameInput == .b { return .B }
        else if gameInput == .x { return .X }
        else if gameInput == .y { return .Y }
        else if gameInput == .start { return .start }
        else if gameInput == .select { return .select }
        else if gameInput == .up { return .up }
        else if gameInput == .down { return .down }
        else if gameInput == .left { return .left }
        else if gameInput == .right { return .right }
        else if gameInput == .l1 { return .L1 }
        else if gameInput == .r1 { return .R1 }
        else if gameInput == .l2 { return .L2 }
        else if gameInput == .r2 { return .R2 }
        else if gameInput == .l3 { return .L3 }
        else if gameInput == .r3 { return .R3 }
        else { return nil }
    }
    
    override func deactivateInput(_ input: Int, playerIndex: Int) {
        guard playerIndex >= 0, playerIndex < Self.portCount else { return }
        if input == WiiGameInput.leftThumbstickUp || input == WiiGameInput.leftThumbstickDown {
            leftThumbstickPositions[playerIndex].y = 0
            LibretroCore.sharedInstance().moveStick(true, x: leftThumbstickPositions[playerIndex].x, y: leftThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.leftThumbstickLeft || input == WiiGameInput.leftThumbstickRight {
            leftThumbstickPositions[playerIndex].x = 0
            LibretroCore.sharedInstance().moveStick(true, x: leftThumbstickPositions[playerIndex].x, y: leftThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.rightThumbstickUp || input == WiiGameInput.rightThumbstickDown {
            rightThumbstickPositions[playerIndex].y = 0
            LibretroCore.sharedInstance().moveStick(false, x: rightThumbstickPositions[playerIndex].x, y: rightThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else if input == WiiGameInput.rightThumbstickLeft || input == WiiGameInput.rightThumbstickRight {
            rightThumbstickPositions[playerIndex].x = 0
            LibretroCore.sharedInstance().moveStick(false, x: rightThumbstickPositions[playerIndex].x, y: rightThumbstickPositions[playerIndex].y, playerIndex: UInt32(playerIndex))
        } else {
            if let gameInput = WiiGameInput(rawValue: input),
                let libretroButton = gameInputToCoreInput(gameInput: gameInput) {
                LibretroCore.sharedInstance().release(libretroButton, playerIndex: UInt32(playerIndex))
            }
        }
    }
}

extension LibretroWiiController {
    /// Classic / GC pads keep the default Wii skin; Wiimote-style devices use the Wiimote skin.
    var usesWiimoteSkin: Bool {
        switch self {
        case .wiimote, .wiimoteSideways, .wiimoteNunchuk,
             .wiimoteMotionPlus, .wiimoteMotionPlusSideways, .wiimoteMotionPlusNunchuk:
            return true
        default:
            return false
        }
    }

    /// Dolphin only binds ControllerEmu shake on Wiimote, sideways, and Nunchuk, including MotionPlus.
    var supportsSimulatedShake: Bool {
        usesWiimoteSkin
    }
}

extension Wii {
    static var nandDirectory: URL {
        URL(fileURLWithPath: R.Path.Dolphin.appendingPathComponent("User/Wii"), isDirectory: true)
    }

    static var systemMenuURL: URL {
        nandDirectory.appendingPathComponent("menu.wad")
    }

    static var systemMenuInstalled: Bool {
        let manager = FileManager.default
        return manager.fileExists(atPath: systemMenuURL.path) &&
            manager.fileExists(atPath: nandDirectory.appendingPathComponent("title/00000001/00000002/content/title.tmd").path) &&
            manager.fileExists(atPath: nandDirectory.appendingPathComponent("keys.bin").path)
    }

    static func importNAND(at url: URL, keys: Data?) throws {
        try WiiNANDImporter(url: url, keys: keys).install()
    }
}

private struct WiiNANDImporter {
    enum ImportError: Error {
        case invalidBackup, missingKeys, invalidFilesystem, invalidSystemMenu
    }

    private let image: FileHandle
    private let keys: Data
    private let filesystem: Data
    // Each cluster contains eight pages, with 0x40 spare/ECC bytes per 0x800-byte page.
    private static let clusterSize = 0x4000
    private static let rawClusterSize = 0x4200

    init(url: URL, keys: Data?) throws {
        image = try FileHandle(forReadingFrom: url)
        let size = try image.seekToEnd()
        guard size == 0x21000000 || size == 0x21000400 else { throw ImportError.invalidBackup }
        if size == 0x21000400 {
            try image.seek(toOffset: 0x21000000)
            self.keys = try image.read(upToCount: 0x400) ?? Data()
        } else {
            self.keys = keys ?? Data()
        }
        guard self.keys.count == 0x400 else { throw ImportError.missingKeys }

        var newest: Data?
        for cluster in stride(from: 0x7f00, to: 0x8000, by: 16) {
            var block = Data()
            for index in cluster..<(cluster + 16) {
                block.append(try Self.readCluster(index, from: image))
            }
            if block.prefix(4) == Data("SFFS".utf8),
               newest == nil || Self.number(block, 4, 4) > Self.number(newest!, 4, 4) {
                newest = block
            }
        }
        guard let newest else { throw ImportError.invalidFilesystem }
        filesystem = newest
    }

    func install() throws {
        let manager = FileManager.default
        let destination = Wii.nandDirectory
        let parent = destination.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }

        var visited = Set<Int>()
        var usedClusters = Set<Int>()
        try extractEntries(startingAt: 0, in: staging, visited: &visited, usedClusters: &usedClusters)
        try keys.write(to: staging.appendingPathComponent("keys.bin"))
        try createSystemMenu(in: staging)

        let keyURLs = [R.Path.System, R.Path.BIOS].map { URL(fileURLWithPath: $0).appendingPathComponent("keys.bin") }
        let previousKeys = try keyURLs.map { url in
            manager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        }
        do {
            for url in keyURLs {
                try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try keys.write(to: url, options: .atomic)
            }
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: staging)
            } else {
                try manager.moveItem(at: staging, to: destination)
            }
        } catch {
            for (url, previous) in zip(keyURLs, previousKeys) {
                if let previous {
                    try? previous.write(to: url, options: .atomic)
                } else {
                    try? manager.removeItem(at: url)
                }
            }
            throw error
        }
    }

    private static func readCluster(_ index: Int, from image: FileHandle) throws -> Data {
        try image.seek(toOffset: UInt64(index * rawClusterSize))
        guard let raw = try image.read(upToCount: rawClusterSize), raw.count == rawClusterSize else {
            throw ImportError.invalidBackup
        }
        var data = Data()
        data.reserveCapacity(clusterSize)
        for page in stride(from: 0, to: rawClusterSize, by: 0x840) {
            data.append(raw[page..<(page + 0x800)])
        }
        return data
    }

    private func extractEntries(startingAt first: Int, in directory: URL, visited: inout Set<Int>, usedClusters: inout Set<Int>) throws {
        var index = first
        while index != 0xffff {
            guard index < 0x17ff, visited.insert(index).inserted else { throw ImportError.invalidFilesystem }
            let entry = 0x1000c + index * 0x20
            let mode = filesystem[entry + 12] & 3
            let child = Int(Self.number(filesystem, entry + 14, 2))
            let sibling = Int(Self.number(filesystem, entry + 16, 2))
            let size = Int(Self.number(filesystem, entry + 18, 4))
            let nameBytes = filesystem[entry..<(entry + 12)].prefix(while: { $0 != 0 })
            let name = Self.escapedName(Data(nameBytes))
            guard index == 0 || !name.isEmpty else { throw ImportError.invalidFilesystem }
            let target = index == 0 ? directory : directory.appendingPathComponent(name)
            switch mode {
            case 1 where index != 0:
                try extractFile(at: target, firstCluster: child, size: size, usedClusters: &usedClusters)
            case 2:
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                try extractEntries(startingAt: child, in: target, visited: &visited, usedClusters: &usedClusters)
            default:
                throw ImportError.invalidFilesystem
            }
            index = sibling
        }
    }

    private func extractFile(at url: URL, firstCluster: Int, size: Int, usedClusters: inout Set<Int>) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ImportError.invalidFilesystem }
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        let key = keys.subdata(in: 0x158..<0x168)
        var remaining = size
        var cluster = firstCluster
        while remaining > 0 {
            guard cluster < 0x7f00, usedClusters.insert(cluster).inserted else { throw ImportError.invalidFilesystem }
            let encrypted = try Self.readCluster(cluster, from: image)
            let decrypted = try Self.crypt(encrypted, key: key, operation: CCOperation(kCCDecrypt))
            let count = min(remaining, Self.clusterSize)
            try output.write(contentsOf: decrypted.prefix(count))
            remaining -= count
            cluster = Int(Self.number(filesystem, 12 + cluster * 2, 2))
        }
    }

    private func createSystemMenu(in root: URL) throws {
        let content = root.appendingPathComponent("title/00000001/00000002/content")
        let tmd = try Data(contentsOf: content.appendingPathComponent("title.tmd"))
        let ticket = try Data(contentsOf: root.appendingPathComponent("ticket/00000001/00000002.tik"))
        guard tmd.count >= 0x1e4, ticket.count >= 0x2a4,
              Self.number(tmd, 0x18c, 8) == 0x0000000100000002,
              Self.number(ticket, 0x1dc, 8) == 0x0000000100000002 else { throw ImportError.invalidSystemMenu }
        let count = Int(Self.number(tmd, 0x1de, 2))
        guard count > 0, tmd.count >= 0x1e4 + count * 0x24 else { throw ImportError.invalidSystemMenu }
        let commonKeyOffset: Int
        switch ticket[0x1f1] {
        case 0: commonKeyOffset = 0x114
        case 1: commonKeyOffset = 0x274
        default: throw ImportError.invalidSystemMenu
        }
        let titleIV = ticket.subdata(in: 0x1dc..<0x1e4) + Data(count: 8)
        let titleKey = try Self.crypt(ticket.subdata(in: 0x1bf..<0x1cf),
                                      key: keys.subdata(in: commonKeyOffset..<(commonKeyOffset + 16)),
                                      operation: CCOperation(kCCDecrypt), iv: titleIV)
        var wadContent = Data()
        let shared = root.appendingPathComponent("shared1")
        let map = (try? Data(contentsOf: shared.appendingPathComponent("content.map"))) ?? Data()
        for index in 0..<count {
            let offset = 0x1e4 + index * 0x24
            let hash = tmd.subdata(in: (offset + 16)..<(offset + 36))
            let file: URL
            if Self.number(tmd, offset + 6, 2) & 0x8000 != 0 {
                guard let entry = stride(from: 0, to: max(0, map.count - 27), by: 28).first(where: {
                    map.subdata(in: ($0 + 8)..<($0 + 28)) == hash
                }), let name = String(data: map[entry..<(entry + 8)], encoding: .ascii),
                    name.count == 8, name.allSatisfy({ $0.isHexDigit }) else { throw ImportError.invalidSystemMenu }
                file = shared.appendingPathComponent(name + ".app")
            } else {
                file = content.appendingPathComponent(String(format: "%08llx.app", Self.number(tmd, offset, 4)))
            }
            let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
            guard UInt64(bytes.count) == Self.number(tmd, offset + 8, 8),
                  Data(Insecure.SHA1.hash(data: bytes)) == hash else { throw ImportError.invalidSystemMenu }
            let iv = tmd.subdata(in: (offset + 4)..<(offset + 6)) + Data(count: 14)
            let alignedContent = bytes + Data(count: (64 - bytes.count % 64) % 64)
            wadContent.append(try Self.crypt(alignedContent, key: titleKey, operation: CCOperation(kCCEncrypt), iv: iv))
        }
        let ios = Self.number(tmd, 0x184, 8)
        let iosPath = String(format: "title/%08llx/%08llx/content/title.tmd", ios >> 32, ios & 0xffffffff)
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent(iosPath).path) else { throw ImportError.invalidSystemMenu }

        // A WAD lets the libretro core launch the System Menu as a title from the imported NAND.
        let certificates = (try? Data(contentsOf: root.appendingPathComponent("sys/cert.sys"))) ?? Data()
        var wad = Data()
        for value: UInt32 in [0x20, 0x49730000, UInt32(certificates.count), 0, UInt32(ticket.count), UInt32(tmd.count), UInt32(wadContent.count), 0] {
            var bigEndian = value.bigEndian
            withUnsafeBytes(of: &bigEndian) { wad.append(contentsOf: $0) }
        }
        for section in [certificates, ticket, tmd, wadContent] {
            wad.append(Data(count: (64 - wad.count % 64) % 64))
            wad.append(section)
        }
        try wad.write(to: root.appendingPathComponent(Wii.systemMenuURL.lastPathComponent))
    }

    private static func crypt(_ data: Data, key: Data, operation: CCOperation, iv: Data = Data(count: 16)) throws -> Data {
        guard !data.isEmpty else { return Data() }
        var result = Data(count: data.count)
        var written = 0
        let status = result.withUnsafeMutableBytes { output in
            data.withUnsafeBytes { input in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), 0,
                                keyBytes.baseAddress, key.count, ivBytes.baseAddress, input.baseAddress, data.count,
                                output.baseAddress, output.count, &written)
                    }
                }
            }
        }
        guard status == kCCSuccess, written == data.count else { throw ImportError.invalidFilesystem }
        return result
    }

    private static func number(_ data: Data, _ offset: Int, _ length: Int) -> UInt64 {
        data[offset..<(offset + length)].reduce(0) { ($0 << 8) | UInt64($1) }
    }

    private static func escapedName(_ data: Data) -> String {
        let name = String(decoding: data, as: UTF8.self)
        if name.allSatisfy({ $0 == "." }) { return name.replacingOccurrences(of: ".", with: "__2e__") }
        return name.replacingOccurrences(of: "__", with: "__5f____5f__").unicodeScalars.map { scalar in
            if scalar.value < 32 || scalar.value == 127 || "\"*/:<>?\\|".unicodeScalars.contains(scalar) {
                return String(format: "__%02x__", scalar.value)
            }
            return String(scalar)
        }.joined()
    }
}
