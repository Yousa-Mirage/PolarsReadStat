//! Small text-decoding helpers shared across the sas/stata/spss readers.

use encoding_rs::Encoding;

/// Trim trailing space and NUL padding from a fixed-width string field.
pub(crate) fn trim_trailing_pad(bytes: &[u8]) -> &[u8] {
    let mut end = bytes.len();
    while end > 0 && (bytes[end - 1] == b' ' || bytes[end - 1] == 0) {
        end -= 1;
    }
    &bytes[..end]
}

/// SAS's C-string convention for fixed-width character columns: trim trailing
/// pad, then also stop at the first embedded NUL (a mid-string NUL
/// terminates the value, matching ReadStat's behavior).
pub(crate) fn trim_padded_c_string(bytes: &[u8]) -> &[u8] {
    let trimmed = trim_trailing_pad(bytes);
    match trimmed.iter().position(|&b| b == 0) {
        Some(nul) => &trimmed[..nul],
        None => trimmed,
    }
}

/// Decode text from a field of a file in `encoding`, appending it to `out`,
/// the way ReadStat (and so haven) converts text with iconv: a character cut
/// off at the end (what a writer leaves when it cuts a multi-byte character
/// at the field's width) is dropped, and each other malformed sequence
/// becomes U+FFFD. A BOM is text like any other: a field isn't a document.
/// Returns whether there was such a malformed sequence (a cut-off last
/// character isn't one).
pub(crate) fn decode_field_into(
    bytes: &[u8],
    encoding: &'static Encoding,
    out: &mut String,
) -> bool {
    if encoding == encoding_rs::UTF_8 {
        if let Ok(s) = std::str::from_utf8(bytes) {
            out.push_str(s);
            return false;
        }
    }
    let mut decoder = encoding.new_decoder_without_bom_handling();
    // `decode_to_string` never grows `out`: reserve the worst case so the
    // whole field is decoded in one call.
    let max_len = decoder
        .max_utf8_buffer_length(bytes.len())
        .unwrap_or_else(|| bytes.len().saturating_mul(4));
    out.reserve(max_len);
    // `last = false`: a sequence the input ends inside stays pending in the
    // decoder instead of becoming U+FFFD, and is dropped with it, as iconv's
    // EINVAL ("incomplete multibyte sequence"), which ReadStat accepts.
    let (_, _, had_errors) = decoder.decode_to_string(bytes, out, false);
    had_errors
}

/// [`decode_field_into`] into a new string.
pub(crate) fn decode_field(bytes: &[u8], encoding: &'static Encoding) -> String {
    let mut out = String::new();
    decode_field_into(bytes, encoding, &mut out);
    out
}

#[cfg(test)]
mod tests {
    use super::{decode_field, decode_field_into};
    use encoding_rs::{
        Encoding, BIG5, EUC_JP, EUC_KR, GB18030, GBK, SHIFT_JIS, UTF_8, WINDOWS_1252,
    };

    /// `text` encoded in `encoding`.
    fn encoded(text: &str, encoding: &'static Encoding) -> Vec<u8> {
        let (bytes, _, unmappable) = encoding.encode(text);
        assert!(!unmappable, "{text:?} in {}", encoding.name());
        bytes.into_owned()
    }

    const MULTI_BYTE: [&Encoding; 7] = [UTF_8, GBK, GB18030, BIG5, SHIFT_JIS, EUC_JP, EUC_KR];

    /// A multi-byte character in each encoding: CJK text all of them have.
    const CHAR: &str = "\u{4e2d}"; // 中

    #[test]
    fn whole_text_is_decoded() {
        for encoding in MULTI_BYTE {
            let text = format!("ab{CHAR}cd{CHAR}");
            assert_eq!(
                decode_field(&encoded(&text, encoding), encoding),
                text,
                "{}",
                encoding.name()
            );
        }
        assert_eq!(
            decode_field(b"D\xfcsseldorf", WINDOWS_1252),
            "D\u{fc}sseldorf"
        );
        assert_eq!(decode_field(b"", UTF_8), "");
    }

    #[test]
    fn a_character_cut_off_at_the_end_is_dropped() {
        for encoding in MULTI_BYTE {
            let bytes = encoded(&format!("ab{CHAR}"), encoding);
            for cut in 1..encoded(CHAR, encoding).len() {
                let field = &bytes[..bytes.len() - cut];
                assert_eq!(
                    decode_field(field, encoding),
                    "ab",
                    "{} cut {cut}",
                    encoding.name()
                );
            }
        }
        // The last byte of a 4-byte UTF-8 character cut off.
        assert_eq!(decode_field(b"ab\xf0\x9f\x98", UTF_8), "ab");
        // A GB18030 4-byte character cut off after 2 bytes.
        let four = encoded("\u{20000}", GB18030);
        assert_eq!(four.len(), 4);
        assert_eq!(decode_field(&[b"ab", &four[..2]].concat(), GB18030), "ab");
    }

    #[test]
    fn malformed_bytes_before_the_end_become_replacement_characters() {
        assert_eq!(decode_field(b"ab\xffdef", UTF_8), "ab\u{fffd}def");
        assert_eq!(decode_field(b"\xe4\xb8xyz", UTF_8), "\u{fffd}xyz");
        // A lead byte followed by a byte that can't continue it.
        let lead = encoded(CHAR, GBK)[0];
        assert_eq!(decode_field(&[b'a', lead, 0x20, b'b'], GBK), "a\u{fffd} b");
    }

    #[test]
    fn a_malformed_byte_at_the_end_that_starts_no_character_becomes_a_replacement_character() {
        assert_eq!(decode_field(b"ab\xff", UTF_8), "ab\u{fffd}");
        assert_eq!(decode_field(b"ab\x80", UTF_8), "ab\u{fffd}");
    }

    #[test]
    fn a_bom_is_kept_as_text() {
        assert_eq!(decode_field(b"\xef\xbb\xbfab", UTF_8), "\u{feff}ab");
    }

    /// Whether `bytes` had malformed sequences, decoded as `encoding`.
    fn had_errors(bytes: &[u8], encoding: &'static Encoding) -> bool {
        decode_field_into(bytes, encoding, &mut String::new())
    }

    #[test]
    fn malformed_bytes_are_reported() {
        assert!(had_errors(b"ab\xffdef", UTF_8));
        assert!(had_errors(b"ab\xff", UTF_8));
        assert!(had_errors(&[b'a', 0x81, 0x20, b'b'], GBK));
    }

    #[test]
    fn whole_and_cut_off_text_is_not_reported() {
        for encoding in MULTI_BYTE {
            let text = encoded(&format!("ab{CHAR}"), encoding);
            assert!(!had_errors(&text, encoding), "{}", encoding.name());
            assert!(
                !had_errors(&text[..text.len() - 1], encoding),
                "{}",
                encoding.name()
            );
        }
        assert!(!had_errors(b"D\xfcsseldorf", WINDOWS_1252));
    }
}
