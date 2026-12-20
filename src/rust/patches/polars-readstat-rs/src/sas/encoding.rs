use encoding_rs::Encoding;

/// Map SAS encoding byte to encoding name (matches C++ implementation);
/// Windows-1252 for a byte that isn't a SAS encoding.
pub fn get_encoding_name(encoding_byte: u8) -> &'static str {
    sas_encoding_name(encoding_byte).unwrap_or("WINDOWS-1252")
}

/// The SAS encoding `encoding_byte` names, or `None` if it isn't one.
fn sas_encoding_name(encoding_byte: u8) -> Option<&'static str> {
    let name = match encoding_byte {
        // No encoding recorded: what SAS writes by default, read as
        // Windows-1252 like ReadStat (and so haven) does.
        0 => "WINDOWS-1252",
        20 => "UTF-8",
        28 => "US-ASCII",
        29 => "ISO-8859-1",
        30 => "ISO-8859-2",
        31 => "ISO-8859-3",
        32 => "ISO-8859-4",
        33 => "ISO-8859-5",
        34 => "ISO-8859-6",
        35 => "ISO-8859-7",
        36 => "ISO-8859-8",
        37 => "ISO-8859-9",
        39 => "ISO-8859-11",
        40 => "ISO-8859-15",
        // Code pages
        41 => "CP437",
        42 => "CP850",
        43 => "CP852",
        44 => "CP857",
        45 => "CP858",
        46 => "CP862",
        47 => "CP864",
        48 => "CP865",
        49 => "CP866",
        50 => "CP869",
        51 => "CP874",
        52 => "CP921",
        53 => "CP922",
        54 => "CP1129",
        55 => "CP720",
        56 => "CP737",
        57 => "CP775",
        58 => "CP860",
        59 => "CP863",
        60 => "WINDOWS-1250",
        61 => "WINDOWS-1251",
        62 => "WINDOWS-1252",
        63 => "WINDOWS-1253",
        64 => "WINDOWS-1254",
        65 => "WINDOWS-1255",
        66 => "WINDOWS-1256",
        67 => "WINDOWS-1257",
        68 => "WINDOWS-1258",
        69 => "MACROMAN",
        70 => "MACARABIC",
        71 => "MACHEBREW",
        72 => "MACGREEK",
        73 => "MACTHAI",
        75 => "MACTURKISH",
        76 => "MACUKRAINE",
        // Asian encodings
        118 => "CP950", // Traditional Chinese
        119 => "EUC-TW",
        123 => "BIG5-HKSCS",
        125 => "GB18030", // Simplified Chinese
        126 => "CP936",   // Simplified Chinese
        128 => "CP1381",
        134 => "EUC-JP", // Japanese
        136 => "CP949",
        137 => "CP942",
        138 => "CP932",
        140 => "EUC-KR",
        141 => "CP949",
        142 => "CP949",
        163 => "MACICELAND",
        167 => "ISO-2022-JP",
        168 => "ISO-2022-KR",
        169 => "ISO-2022-CN",
        172 => "ISO-2022-CN-EXT",
        205 => "GB18030",
        227 => "ISO-8859-14",
        242 => "ISO-8859-13",
        245 => "MACCROATIAN",
        246 => "MACCYRILLIC",
        247 => "MACROMANIA",
        248 => "SHIFT_JISX0213",
        _ => return None,
    };
    Some(name)
}

/// SAS encodings that `get_encoding` can only substitute another encoding
/// for: text other than ASCII may be decoded wrong.
fn is_substitute(name: &str) -> bool {
    matches!(
        name,
        // DOS and IBM code pages, decoded as Windows-1252.
        "CP437" | "CP720" | "CP737" | "CP775" | "CP850" | "CP852" | "CP857" | "CP858"
            | "CP860" | "CP862" | "CP863" | "CP864" | "CP865" | "CP869" | "CP921" | "CP922"
            | "CP1129"
            // Mac encodings, decoded as MacRoman.
            | "MACARABIC" | "MACHEBREW" | "MACGREEK" | "MACTHAI" | "MACTURKISH"
            | "MACICELAND" | "MACCROATIAN" | "MACROMANIA"
            // CJK encodings, decoded as the closest one `encoding_rs` has.
            | "EUC-TW" | "CP1381" | "CP942" | "SHIFT_JISX0213" | "ISO-2022-KR"
            | "ISO-2022-CN" | "ISO-2022-CN-EXT"
    )
}

/// The warning for a file in the SAS encoding `encoding_byte`, if its text
/// can't be decoded as that encoding: the byte isn't a SAS encoding, or
/// `get_encoding` substitutes another for it.
pub(crate) fn unsupported_encoding(encoding_byte: u8) -> Option<crate::WarningKind> {
    let name = sas_encoding_name(encoding_byte);
    if name.is_some_and(|name| !is_substitute(name)) {
        return None;
    }
    Some(crate::WarningKind::SasEncoding {
        code: encoding_byte,
        name,
        decoded_as: get_encoding(encoding_byte).name(),
    })
}

/// Get encoding_rs Encoding from SAS encoding byte
pub fn get_encoding(encoding_byte: u8) -> &'static Encoding {
    encoding_for_name(get_encoding_name(encoding_byte)).unwrap_or(encoding_rs::WINDOWS_1252)
}

/// The `encoding_rs` encoding for the SAS encoding `name`, or the closest
/// one (see `is_substitute`); `None` if there is none.
fn encoding_for_name(name: &str) -> Option<&'static Encoding> {
    let encoding = match name {
        "UTF-8" => encoding_rs::UTF_8,
        "US-ASCII" => encoding_rs::WINDOWS_1252, // ASCII is subset of Windows-1252
        "ISO-8859-1" => encoding_rs::WINDOWS_1252, // Latin-1 is subset of Windows-1252
        "ISO-8859-2" => encoding_rs::ISO_8859_2,
        "ISO-8859-3" => encoding_rs::ISO_8859_3,
        "ISO-8859-4" => encoding_rs::ISO_8859_4,
        "ISO-8859-5" => encoding_rs::ISO_8859_5,
        "ISO-8859-6" => encoding_rs::ISO_8859_6,
        "ISO-8859-7" => encoding_rs::ISO_8859_7,
        "ISO-8859-8" => encoding_rs::ISO_8859_8,
        "ISO-8859-9" => encoding_rs::WINDOWS_1254, // ISO-8859-9 is similar to Windows-1254
        "ISO-8859-11" => encoding_rs::WINDOWS_874, // ISO-8859-11 is Thai, similar to Windows-874
        "ISO-8859-13" => encoding_rs::ISO_8859_13,
        "ISO-8859-14" => encoding_rs::ISO_8859_14,
        "ISO-8859-15" => encoding_rs::ISO_8859_15,
        "CP874" => encoding_rs::WINDOWS_874,
        "CP866" => encoding_rs::IBM866,
        "WINDOWS-1250" => encoding_rs::WINDOWS_1250,
        "WINDOWS-1251" => encoding_rs::WINDOWS_1251,
        "WINDOWS-1252" => encoding_rs::WINDOWS_1252,
        "WINDOWS-1253" => encoding_rs::WINDOWS_1253,
        "WINDOWS-1254" => encoding_rs::WINDOWS_1254,
        "WINDOWS-1255" => encoding_rs::WINDOWS_1255,
        "WINDOWS-1256" => encoding_rs::WINDOWS_1256,
        "WINDOWS-1257" => encoding_rs::WINDOWS_1257,
        "WINDOWS-1258" => encoding_rs::WINDOWS_1258,
        // Asian encodings
        "CP950" => encoding_rs::BIG5,      // Traditional Chinese
        "BIG5-HKSCS" => encoding_rs::BIG5, // No direct support; use BIG5
        "EUC-TW" => encoding_rs::BIG5,     // No direct support; use BIG5
        "GB18030" => encoding_rs::GB18030,
        "CP936" => encoding_rs::GBK,      // Simplified Chinese
        "CP1381" => encoding_rs::GB18030, // Closest available
        "EUC-JP" => encoding_rs::EUC_JP,
        "CP932" => encoding_rs::SHIFT_JIS,
        "CP942" => encoding_rs::SHIFT_JIS,
        "SHIFT_JISX0213" => encoding_rs::SHIFT_JIS,
        "CP949" => encoding_rs::EUC_KR, // Closest available
        "EUC-KR" => encoding_rs::EUC_KR,
        "ISO-2022-JP" => encoding_rs::ISO_2022_JP,
        "ISO-2022-KR" => encoding_rs::EUC_KR, // No direct support; closest available
        "ISO-2022-CN" => encoding_rs::GB18030, // No direct support; closest available
        "ISO-2022-CN-EXT" => encoding_rs::GB18030, // No direct support; closest available
        // Mac encodings
        "MACROMAN" => encoding_rs::MACINTOSH,
        "MACARABIC" => encoding_rs::MACINTOSH,
        "MACHEBREW" => encoding_rs::MACINTOSH,
        "MACGREEK" => encoding_rs::MACINTOSH,
        "MACTHAI" => encoding_rs::MACINTOSH,
        "MACTURKISH" => encoding_rs::MACINTOSH,
        // `encoding_rs`'s x-mac-cyrillic is the Ukrainian variant.
        "MACUKRAINE" => encoding_rs::X_MAC_CYRILLIC,
        "MACICELAND" => encoding_rs::MACINTOSH,
        "MACCROATIAN" => encoding_rs::MACINTOSH,
        "MACROMANIA" => encoding_rs::MACINTOSH,
        "MACCYRILLIC" => encoding_rs::X_MAC_CYRILLIC,
        _ => return None,
    };
    Some(encoding)
}

/// Decode bytes to UTF-8 string using the specified encoding byte.
/// ISO-8859-1 needs special handling because encoding_rs maps it to Windows-1252.
/// Other text is decoded as `text_utils::decode_field` does.
pub fn decode_string(bytes: &[u8], encoding_byte: u8, encoding: &'static Encoding) -> String {
    if encoding_byte == 29 {
        // ISO-8859-1 is a 1:1 mapping of bytes to Unicode code points U+0000..U+00FF.
        return bytes.iter().map(|&b| b as char).collect();
    }

    crate::text_utils::decode_field(bytes, encoding)
}

/// Decode bytes into `out` without allocating a String per call.
///
/// For valid UTF-8 this is a plain memcpy. For Latin-1 (encoding_byte 29) each
/// byte is converted in place. Other text is decoded as `decode_field_into`
/// does (a cut-off last character dropped, other malformed bytes U+FFFD),
/// returning whether there were malformed bytes.
pub(crate) fn decode_string_into(
    bytes: &[u8],
    encoding_byte: u8,
    encoding: &'static Encoding,
    out: &mut String,
) -> bool {
    if encoding_byte == 29 {
        // Latin-1: each byte is the code point U+0000..U+00FF.
        out.extend(bytes.iter().map(|&b| char::from(b)));
        return false;
    }

    // Valid UTF-8 is a plain memcpy, with no allocation.
    crate::text_utils::decode_field_into(bytes, encoding, out)
}

#[cfg(test)]
mod tests {
    use super::{
        encoding_for_name, get_encoding, is_substitute, sas_encoding_name, unsupported_encoding,
    };
    use crate::WarningKind;

    #[test]
    fn every_sas_encoding_decoded_as_itself_has_an_encoding() {
        for byte in 0..=u8::MAX {
            if let Some(name) = sas_encoding_name(byte) {
                if !is_substitute(name) {
                    assert!(encoding_for_name(name).is_some(), "{name} (code {byte})");
                }
            }
        }
    }

    #[test]
    fn sas_encodings_decoded_as_themselves_are_not_warned_about() {
        for byte in [0, 20, 28, 29, 62, 118, 125, 134, 138, 140, 246, 76] {
            assert_eq!(unsupported_encoding(byte), None, "code {byte}");
        }
    }

    #[test]
    fn a_substituted_sas_encoding_is_warned_about_with_what_it_was_decoded_as() {
        assert_eq!(
            unsupported_encoding(70),
            Some(WarningKind::SasEncoding {
                code: 70,
                name: Some("MACARABIC"),
                decoded_as: "macintosh",
            })
        );
        assert_eq!(
            unsupported_encoding(41),
            Some(WarningKind::SasEncoding {
                code: 41,
                name: Some("CP437"),
                decoded_as: "windows-1252",
            })
        );
    }

    #[test]
    fn an_unknown_sas_encoding_is_warned_about_and_decoded_as_windows_1252() {
        assert_eq!(get_encoding(99), encoding_rs::WINDOWS_1252);
        assert_eq!(
            unsupported_encoding(99),
            Some(WarningKind::SasEncoding {
                code: 99,
                name: None,
                decoded_as: "windows-1252",
            })
        );
    }

    #[test]
    fn mac_ukrainian_is_decoded_as_x_mac_cyrillic() {
        assert_eq!(get_encoding(76), encoding_rs::X_MAC_CYRILLIC);
    }
}
