// GBNCore: port of GBN_MAKER.exe (TC20_BIN2GBN) firmware packing logic.
// Layout recovered from the original CIL (btnStartMake_Click, openFileDialog1_FileOk,
// crc32_st, StructToBytes, RGB888to565/RGB565to888).
import Foundation

enum GBN {
    static let headerSize = 2048
    static let binStart: Int = 0x0800_C000
    static let styleOffset = 0x0804_0900 - binStart   // 0x34900: 5 x u16 little-endian
    static let imageOffset = 0x0804_0A00 - binStart   // 0x34A00: 320x240 RGB565 big-endian
    static let width = 320, height = 240
    static let imageBytes = width * height * 2
    static let x1: UInt32 = 536_887_044               // 0x20003F04
    static let x2: UInt32 = 134_364_932               // 0x08023F04
    static let version: UInt32 = 10020

    struct Style: Equatable {
        // order matches StyleColorStruct: work, sleep, shut, info, warn (24-bit RGB)
        var colors: [UInt32]
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ d: String) { description = d }
    }

    // RGB888to565: (R&0xF8)<<8 | (G&0xFC)<<3 | B>>3 ; same bit ops as the original on Int32.
    static func rgb888to565(_ x: Int32) -> UInt16 {
        var v: UInt16 = UInt16(truncatingIfNeeded: ((x >> 16) & 248) << 8)
        v = UInt16(truncatingIfNeeded: Int32(v) | (((x >> 8) & 252) << 3))
        v = UInt16(truncatingIfNeeded: Int32(v) | ((x & 255) >> 3))
        return v
    }

    static func rgb565to888(_ v: UInt16) -> UInt32 {
        let b = UInt32((v & 31) << 3), g = UInt32(((v >> 5) & 63) << 2), r = UInt32(((v >> 11) & 31) << 3)
        return r << 16 | g << 8 | b
    }

    // Bitwise CRC used by the bootloader: poly 0x04C11DB7, init 0xFFFFFFFF, each input byte is
    // fed as one 32-bit word (value 0..255, no reflection, no final xor).
    static func crc(_ data: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        let poly: UInt32 = 79_764_919
        for byte in data {
            var mask: UInt32 = 0x8000_0000
            for _ in 0..<32 {
                crc = (crc & 0x8000_0000) != 0 ? (crc << 1) ^ poly : crc << 1
                if (UInt32(byte) & mask) != 0 { crc ^= poly }
                mask >>= 1
            }
        }
        return crc
    }

    static let maxFirmwareSize = 1 << 20   // sanity bound; real images are ~400 KB

    struct Header: Equatable {
        var x1, x2, crc, version, length, end: UInt32
    }

    private static func le32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
    }

    /// Checks that a raw firmware image can hold the style block and background image.
    static func validateFirmware(_ fw: [UInt8]) throws {
        let need = imageOffset + imageBytes
        guard fw.count >= need else {
            throw Failure("Firmware too small: \(fw.count) bytes, need at least \(need) "
                + "(style block at 0x\(String(styleOffset, radix: 16)), background 0x\(String(imageOffset, radix: 16))..0x\(String(need, radix: 16))). Is this a Geeboon firmware .bin?")
        }
        guard fw.count <= maxFirmwareSize else {
            throw Failure("Firmware too large: \(fw.count) bytes (limit \(maxFirmwareSize)). Wrong file?")
        }
    }

    /// Parses and verifies a .gbn container: magic words, length, CRC. Returns header and firmware body.
    static func parseGBN(_ bytes: [UInt8]) throws -> (header: Header, body: [UInt8]) {
        guard bytes.count > headerSize else { throw Failure("Not a .gbn: \(bytes.count) bytes, header alone is \(headerSize)") }
        let h = Header(x1: le32(bytes, 0), x2: le32(bytes, 4), crc: le32(bytes, 8), version: le32(bytes, 12),
                       length: le32(bytes, 16), end: le32(bytes, 20))
        guard h.x1 == x1, h.x2 == x2 else { throw Failure("Not a .gbn: bad magic (0x\(String(h.x1, radix: 16)), 0x\(String(h.x2, radix: 16)))") }
        guard h.end == 0xFFFF_FFFF else { throw Failure("Bad .gbn header terminator 0x\(String(h.end, radix: 16))") }
        let body = Array(bytes[headerSize...])
        guard Int(h.length) == body.count else { throw Failure(".gbn length mismatch: header says \(h.length), file has \(body.count) bytes (truncated?)") }
        let actual = crc(body)
        guard actual == h.crc else {
            throw Failure(".gbn CRC mismatch: header 0x\(String(h.crc, radix: 16, uppercase: true)), computed 0x\(String(actual, radix: 16, uppercase: true)) (corrupted file)")
        }
        return (h, body)
    }

    /// Input may be .bin/.hex (raw, original behaviour) or .gbn (header verified, then stripped).
    static func loadFirmware(_ url: URL) throws -> [UInt8] {
        var bytes: [UInt8]
        do { bytes = [UInt8](try Data(contentsOf: url)) } catch { throw Failure("打开固件错误: \(error.localizedDescription)") }
        if url.pathExtension.lowercased().contains("gbn") { bytes = try parseGBN(bytes).body }
        try validateFirmware(bytes)
        return bytes
    }

    static func readStyle(_ fw: [UInt8]) throws -> Style {
        guard fw.count >= styleOffset + 10 else { throw Failure("Firmware too short for style block") }
        let c = (0..<5).map { i -> UInt32 in
            let o = styleOffset + 2 * i
            return rgb565to888(UInt16(fw[o]) | UInt16(fw[o + 1]) << 8)
        }
        return Style(colors: c)
    }

    /// Returns tightly packed RGB (3 bytes/pixel), row-major, 320x240.
    static func readImage(_ fw: [UInt8]) throws -> [UInt8] {
        guard fw.count >= imageOffset + imageBytes else { throw Failure("Firmware too short for background image") }
        var out = [UInt8](); out.reserveCapacity(width * height * 3)
        var o = imageOffset
        for _ in 0..<(width * height) {
            let c = rgb565to888(UInt16(fw[o]) << 8 | UInt16(fw[o + 1])); o += 2
            out += [UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255)]
        }
        return out
    }

    /// rgb: 320x240 packed RGB. style: nil leaves the firmware colours untouched.
    static func build(firmware fwIn: [UInt8], rgb: [UInt8]?, style: Style?) throws -> [UInt8] {
        try validateFirmware(fwIn)
        var fw = fwIn
        if let rgb {
            guard rgb.count == width * height * 3 else { throw Failure("Image must be 320x240") }
            guard fw.count >= imageOffset + imageBytes else { throw Failure("Firmware too short for background image") }
            var o = imageOffset
            for i in 0..<(width * height) {
                let v = rgb888to565(Int32(rgb[3 * i]) << 16 | Int32(rgb[3 * i + 1]) << 8 | Int32(rgb[3 * i + 2]))
                fw[o] = UInt8(v >> 8); fw[o + 1] = UInt8(v & 255); o += 2
            }
        }
        if let style {
            guard fw.count >= styleOffset + 10 else { throw Failure("Firmware too short for style block") }
            var o = styleOffset
            for c in style.colors {
                let v = rgb888to565(Int32(truncatingIfNeeded: c))
                fw[o] = UInt8(v & 255); fw[o + 1] = UInt8(v >> 8); o += 2
            }
        }
        var header = [UInt8]()
        for w in [x1, x2, crc(fw), version, UInt32(fw.count), 0xFFFF_FFFF] {
            header += [UInt8(w & 255), UInt8(w >> 8 & 255), UInt8(w >> 16 & 255), UInt8(w >> 24 & 255)]
        }
        // The original pads the remaining header bytes with Random.Next(255).
        while header.count < headerSize { header.append(UInt8.random(in: 0...254)) }
        return header + fw
    }

    static func outputName(bin: String, pic: String) -> String {
        func stem(_ p: String) -> String { URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent }
        return stem(bin) + "_" + (pic.isEmpty ? "" : stem(pic)) + ".gbn"
    }
}
