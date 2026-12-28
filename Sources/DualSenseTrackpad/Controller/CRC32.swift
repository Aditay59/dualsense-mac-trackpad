import Foundation

/// Standard IEEE 802.3 CRC-32 used for DualSense Bluetooth output/feature reports.
/// Sony prepends a report-type seed byte:
/// - `0xA2` for Bluetooth Output Reports (e.g. `0x31`)
/// - `0xA3` for Bluetooth Feature Reports (e.g. `0x05`)
public enum DualSenseCRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    public static func compute(seed: UInt8, bytes: ArraySlice<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        crc = table[Int((crc ^ UInt32(seed)) & 0xFF)] ^ (crc >> 8)
        for byte in bytes {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    /// Writes the CRC-32 into the last 4 bytes of a DualSense Bluetooth report in little-endian order.
    public static func appendBluetoothCRC32(to report: inout [UInt8], seed: UInt8 = 0xA2) {
        guard report.count >= 5 else { return }
        let payloadEnd = report.count - 4
        let crc = compute(seed: seed, bytes: report[0..<payloadEnd])
        report[payloadEnd]     = UInt8(truncatingIfNeeded: crc)
        report[payloadEnd + 1] = UInt8(truncatingIfNeeded: crc >> 8)
        report[payloadEnd + 2] = UInt8(truncatingIfNeeded: crc >> 16)
        report[payloadEnd + 3] = UInt8(truncatingIfNeeded: crc >> 24)
    }
}
