import Foundation

/// Minimal structural fixtures: little-endian Mach-O, big-endian code-signing blobs.
/// CodeDirectory bytes are opaque here; these tests exercise extraction, not signature validation.
enum SignedMachOFixture {
    static func signedImage(codeDirectoryFirst: Bool = true, derOnly: Bool = false) throws -> Data {
        let containers = ["iCloud.com.arclabs.favres", "iCloud.com.arclabs.favres.photos"]
        let entitlements = ["com.apple.developer.icloud-container-identifiers": containers]
        let plist = try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0)
        let entitlement = words([derOnly ? 0xFADE_7172 : 0xFADE_7171, UInt32(8 + plist.count)], bigEndian: true)
            + (derOnly ? Data([0x30, 0x00]) : plist)
        // DER bytes deliberately have their own length, not the XML fixture's length.
        var payload = entitlement
        if derOnly {
            replaceWord(in: &payload, at: 4, with: 10, bigEndian: true)
        }
        let indexSize = codeDirectoryFirst ? 28 : 20
        let directory = words([0xFADE_0C02, 8], bigEndian: true)
        var signature = words([0xFADE_0CC0,
                               UInt32(indexSize + (codeDirectoryFirst ? directory.count : 0) + payload.count),
                               codeDirectoryFirst ? 2 : 1], bigEndian: true)
        if codeDirectoryFirst {
            signature.append(words([0, UInt32(indexSize)], bigEndian: true))
        }
        signature.append(words([derOnly ? 7 : 5, UInt32(indexSize + (codeDirectoryFirst ? directory.count : 0))],
                               bigEndian: true))
        if codeDirectoryFirst {
            signature.append(directory)
        }
        signature.append(payload)
        let command = words([0x1D, 16, 48, UInt32(signature.count)], bigEndian: false)
        return header(commandCount: 1, commandSize: 16) + command + signature
    }

    static func unsignedImage() -> Data {
        header(commandCount: 0, commandSize: 0)
    }

    static func fat(slices: [Data]) -> Data {
        var image = words([0xCAFE_BABE, UInt32(slices.count)], bigEndian: true)
        var offset = 8 + slices.count * 20
        for slice in slices {
            // fat_arch: cputype, cpusubtype, offset, size, align (2^0 permits packed fixtures).
            image.append(words([0x0100_000C, 0, UInt32(offset), UInt32(slice.count), 0], bigEndian: true))
            offset += slice.count
        }
        for slice in slices {
            image.append(slice)
        }
        return image
    }

    static func malformed(_ condition: String) throws -> Data {
        // A single XML entry isolates bounds checks from the slot-zero regression.
        var image = try signedImage(codeDirectoryFirst: false)
        let shortenedSignatureSize = UInt32(image.count - 49)
        let edits: [String: (offset: Int, value: UInt32)] = ["short-load-command": (36, 8),
                                                             "short-command-table": (20, 8),
                                                             "empty-signature-range": (44, 0),
                                                             "short-signature-range": (44, 12),
                                                             "short-superblob": (52, 8),
                                                             "zero-blob-count": (56, 0),
                                                             "oversized-index": (56, .max),
                                                             "payload-outside-superblob": (52,
                                                                                           shortenedSignatureSize),
                                                             "payload-outside-signature": (44,
                                                                                           shortenedSignatureSize)]
        if let edit = edits[condition] {
            replaceWord(in: &image, at: edit.offset, with: edit.value, bigEndian: edit.offset >= 48)
        } else if condition == "payload-outside-slice" || condition == "slice-outside-image" {
            image = fat(slices: [image])
            let declaredSize = condition == "payload-outside-slice" ? image.count - 29 : image.count
            replaceWord(in: &image, at: 20, with: UInt32(declaredSize), bigEndian: true)
        } else {
            preconditionFailure("Unknown malformed Mach-O fixture")
        }
        return image
    }

    static func unsupported(_ condition: String) throws -> Data {
        switch condition {
        case "unsigned":
            return unsignedImage()
        case "der-only":
            return try signedImage(codeDirectoryFirst: false, derOnly: true)
        case "truncated-header":
            return Data(unsignedImage().prefix(20))
        case "truncated-signature":
            return try Data(signedImage(codeDirectoryFirst: false).dropLast())
        case "invalid-plist":
            var image = try signedImage(codeDirectoryFirst: false)
            // XML payload begins after the 48-byte Mach-O prefix + 20-byte SuperBlob + 8-byte blob.
            image.replaceSubrange(76 ..< image.count, with: repeatElement(UInt8(0), count: image.count - 76))
            return image
        default:
            preconditionFailure("Unknown unsupported Mach-O fixture")
        }
    }

    private static func header(commandCount: UInt32, commandSize: UInt32) -> Data {
        words([0xFEED_FACF, 0x0100_000C, 0, 2, commandCount, commandSize, 0, 0], bigEndian: false)
    }

    private static func words(_ values: [UInt32], bigEndian: Bool) -> Data {
        var data = Data()
        for value in values {
            var encoded = bigEndian ? value.bigEndian : value.littleEndian
            Swift.withUnsafeBytes(of: &encoded) { data.append(contentsOf: $0) }
        }
        return data
    }

    private static func replaceWord(in data: inout Data, at offset: Int, with value: UInt32, bigEndian: Bool) {
        data.replaceSubrange(offset ..< offset + 4, with: words([value], bigEndian: bigEndian))
    }
}
