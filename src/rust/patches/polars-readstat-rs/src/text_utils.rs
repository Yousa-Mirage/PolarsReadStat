//! Small text-decoding helpers shared across the sas/stata/spss readers.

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

/// `bytes` without a UTF-8 character cut off at its end: what a fixed-width
/// string field holds when the writer cut a multi-byte character at the
/// field's width, and ReadStat (and so haven) drops. Anything else, valid or
/// not, is kept.
pub(crate) fn without_cut_off_char(bytes: &[u8]) -> &[u8] {
    // A cut-off character is a lead byte and at most two continuation bytes
    // (a 4-byte character missing its last), so its lead is in the last 3.
    let tail = bytes.len().saturating_sub(3);
    let Some(lead) = bytes[tail..].iter().rposition(|&b| b & 0xC0 != 0x80) else {
        return bytes;
    };
    let start = tail + lead;
    match std::str::from_utf8(&bytes[start..]) {
        // No error length: the input ended inside a character.
        Err(err) if err.error_len().is_none() => &bytes[..start],
        _ => bytes,
    }
}

#[cfg(test)]
mod tests {
    use super::without_cut_off_char;

    #[test]
    fn a_character_cut_off_at_the_end_is_dropped() {
        // "中" is e4 b8 ad; "😀" is f0 9f 98 80.
        assert_eq!(without_cut_off_char(b"ab\xe4\xb8"), b"ab");
        assert_eq!(without_cut_off_char(b"ab\xe4"), b"ab");
        assert_eq!(without_cut_off_char(b"ab\xf0\x9f\x98"), b"ab");
        assert_eq!(without_cut_off_char(b"\xe4\xb8"), b"");
    }

    #[test]
    fn complete_text_is_kept() {
        assert_eq!(without_cut_off_char(b""), b"");
        assert_eq!(without_cut_off_char(b"abc"), b"abc");
        assert_eq!(without_cut_off_char("ab中".as_bytes()), "ab中".as_bytes());
        assert_eq!(without_cut_off_char("😀".as_bytes()), "😀".as_bytes());
    }

    #[test]
    fn malformed_bytes_that_are_not_a_cut_off_character_are_kept() {
        assert_eq!(without_cut_off_char(b"ab\xff"), b"ab\xff");
        assert_eq!(without_cut_off_char(b"ab\xe4\xb8x"), b"ab\xe4\xb8x");
        assert_eq!(without_cut_off_char(b"ab\x80\x80"), b"ab\x80\x80");
    }
}
