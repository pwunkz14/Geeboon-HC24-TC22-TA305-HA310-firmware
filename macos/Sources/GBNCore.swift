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

    /// Input may be .bin/.hex (raw, original behaviour) or .gbn (first 2048 bytes are the header).
    static func loadFirmware(_ url: URL) throws -> [UInt8] {
        var bytes: [UInt8]
        do { bytes = [UInt8](try Data(contentsOf: url)) } catch { throw Failure("打开固件错误: \(error.localizedDescription)") }
        if url.pathExtension.lowercased().contains("gbn") {
            guard bytes.count > headerSize else { throw Failure("File too short for .gbn") }
            bytes.removeFirst(headerSize)
        }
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
