use crate::buffer::Buffer;
use crate::constants::*;
use crate::data::{is_known_metadata_signature, mix_page_data_start, DataSubheader};
use crate::encoding;
use crate::error::{Error, Result};
use crate::page::{PageHeader, PageReader, PageSubheader};
use crate::source::{LocalFileSource, ReadSource};
use crate::types::{Column, ColumnType, Compression, Endian, Format, Header, Metadata};
use std::io::{BufReader, Read, Seek, SeekFrom};
use std::path::Path;

/// Try a fast metadata read that stops at the first DATA page, then falls back
/// to a full file scan (which handles rare AMD pages after data pages).
pub fn read_metadata_from_path(
    path: &Path,
    header: &Header,
    endian: Endian,
    format: Format,
) -> Result<(Metadata, Vec<DataSubheader>, usize, usize)> {
    read_metadata_from_source(&LocalFileSource::new(path), header, endian, format)
}

/// Same as [`read_metadata_from_path`] but backed by any [`ReadSource`].
pub fn read_metadata_from_source(
    source: &dyn ReadSource,
    header: &Header,
    endian: Endian,
    format: Format,
) -> Result<(Metadata, Vec<DataSubheader>, usize, usize)> {
    let log_fallback = std::env::var_os("POLARS_READSTAT_METADATA_FALLBACK_LOG").is_some();

    let mut file = BufReader::new(source.open_reader()?);
    file.seek(SeekFrom::Start(header.header_length as u64))?;
    match read_metadata_inner(file, header, endian, format, true) {
        Ok(result) => {
            if log_fallback {
                eprintln!("[metadata] fast-pass used");
            }
            return Ok(result);
        }
        Err(err) => {
            if log_fallback {
                eprintln!("[metadata] fast-pass failed: {err}");
            }
            // Fast path failed (incomplete metadata or AMD pages needed) — full scan.
        }
    }

    // Fast path failed (incomplete metadata or AMD pages needed) — full scan.
    let mut file = BufReader::new(source.open_reader()?);
    file.seek(SeekFrom::Start(header.header_length as u64))?;
    let result = read_metadata_inner(file, header, endian, format, false);
    if log_fallback {
        match &result {
            Ok(_) => eprintln!("[metadata] fallback succeeded"),
            Err(err) => eprintln!("[metadata] fallback failed: {err}"),
        }
    }
    result
}

/// Read metadata from SAS7BDAT file.
/// Returns (metadata, initial_data_subheaders, first_data_page, mix_data_rows).
/// - `first_data_page`: 0-based index of the first non-metadata (DATA) page.
/// - `mix_data_rows`: total data rows on MIX pages encountered before the first DATA page.
///   These rows are returned by the DataReader before any DATA-page rows.
pub fn read_metadata<R: Read + Seek>(
    reader: R,
    header: &Header,
    endian: Endian,
    format: Format,
) -> Result<(Metadata, Vec<DataSubheader>, usize, usize)> {
    read_metadata_inner(reader, header, endian, format, false)
}

fn read_metadata_inner<R: Read + Seek>(
    reader: R,
    header: &Header,
    endian: Endian,
    format: Format,
    stop_at_first_data_page: bool,
) -> Result<(Metadata, Vec<DataSubheader>, usize, usize)> {
    use crate::types::PageType;

    let page_bit_offset: usize = match format {
        Format::Bit64 => 32,
        Format::Bit32 => 16,
    };
    let integer_size: usize = match format {
        Format::Bit64 => 8,
        Format::Bit32 => 4,
    };

    let mut page_reader = PageReader::new(reader, header.clone(), endian, format);
    let mut metadata_builder = MetadataBuilder::new(header.encoding_byte);
    let mut pages_read = 0usize;
    let mut first_data_page: Option<usize> = None;
    let mut mix_data_rows = 0usize;

    loop {
        if !page_reader.read_page()? {
            break;
        }
        let page_idx = pages_read;
        pages_read += 1;

        let page_header = page_reader.get_page_header()?;
        if !is_metadata_page_type(&page_header) {
            if first_data_page.is_none() {
                first_data_page = Some(page_idx);
            }
            // Fast path: stop scanning as soon as we hit the first DATA page.
            // AMD pages (which can appear after data pages) are extremely rare;
            // if build() fails, the caller will fall back to a full scan.
            if stop_at_first_data_page {
                break;
            }
            continue;
        }

        let subheaders = page_reader.get_subheaders(&page_header)?;
        let page_buffer = page_reader.page_buffer();
        let buf = Buffer::from_slice(page_buffer, endian);

        for subheader in subheaders.iter() {
            metadata_builder.process_subheader(&buf, subheader, format)?;
        }

        // For MIX pages in fast mode, stop if we can tell this page is data-bearing.
        if stop_at_first_data_page
            && is_fast_stop_on_mix_page(
                &page_header,
                &subheaders,
                page_buffer,
                format,
                metadata_builder.row_length,
                page_bit_offset,
                header.page_length,
                header.sas_release.as_str(),
            )
        {
            if first_data_page.is_none() {
                first_data_page = Some(page_idx);
            }
            break;
        }

        // For MIX pages, count data rows they contain (uncompressed files only).
        // Do this AFTER processing subheaders so row_length / mix_page_row_count
        // are available even when the ROW_SIZE subheader lives on this same page.
        if matches!(page_header.page_type, PageType::Mix) {
            if let (Some(row_length), Some(mix_row_count)) = (
                metadata_builder.row_length.filter(|&v| v > 0),
                metadata_builder.mix_page_row_count,
            ) {
                let data_start = mix_page_data_start(
                    page_buffer,
                    header.sas_release.as_str(),
                    page_bit_offset,
                    page_header.subheader_count as usize,
                    integer_size,
                );
                let available = header.page_length.saturating_sub(data_start);
                let max_fit = available / row_length;
                // As the DataReader reads the page: the ROW_SIZE page row count, capped
                // at the file's rows and at what fits, less deleted rows.
                let total_rows = metadata_builder.row_count.unwrap_or(mix_row_count);
                let bitmap_rows = mix_row_count.min(total_rows);
                let rows = max_fit.min(bitmap_rows);
                let added = if page_header.has_deleted_rows {
                    crate::data::live_rows_on_flagged_page(
                        page_buffer,
                        format,
                        endian,
                        data_start,
                        bitmap_rows,
                        row_length,
                        rows,
                    )?
                    .len()
                } else {
                    rows
                };
                mix_data_rows += added;
            }
        }

        // For compressed files, first_data_page is the first META page that carries
        // data subheaders. Do this after subheader processing so row_length is known.
        if first_data_page.is_none()
            && metadata_builder.compression != Compression::None
            && !matches!(page_header.page_type, PageType::Mix)
        {
            if let Some(row_length) = metadata_builder.row_length.filter(|&v| v > 0) {
                if page_has_data_subheaders(&subheaders, page_buffer, row_length) {
                    first_data_page = Some(page_idx);
                    if stop_at_first_data_page {
                        break;
                    }
                }
            }
        }
    }

    // If no DATA pages were encountered, fall back to the total pages read.
    let first_data_page = first_data_page.unwrap_or(pages_read.saturating_sub(1));

    // Fast path: require complete metadata before trusting an early-stop result.
    // This catches old SAS files where column subheaders are interleaved with data pages —
    // build() might succeed with partial data, but is_complete() ensures we saw everything.
    if stop_at_first_data_page && !metadata_builder.is_complete() {
        return Err(Error::MissingMetadata);
    }

    // Don't collect data_subheaders - causes issues with page state management
    // Instead, filter during data reading phase
    let data_subheaders = Vec::new();
    let metadata = metadata_builder.build()?;
    Ok((metadata, data_subheaders, first_data_page, mix_data_rows))
}

fn is_fast_stop_on_mix_page(
    page_header: &PageHeader,
    subheaders: &[PageSubheader],
    page_buffer: &[u8],
    format: Format,
    row_length: Option<usize>,
    page_bit_offset: usize,
    page_length: usize,
    sas_release: &str,
) -> bool {
    use crate::types::PageType;

    if !matches!(page_header.page_type, PageType::Mix) {
        return false;
    }

    let Some(row_length) = row_length.filter(|&value| value > 0) else {
        return false;
    };

    // Empty MIX page with no subheaders is most likely row-data payload.
    if subheaders.is_empty() {
        return true;
    }

    // If any subheader looks like a data row subheader, this is a data-bearing MIX page.
    if subheaders
        .iter()
        .any(|subheader| is_mix_data_subheader(subheader, page_buffer, row_length))
    {
        return true;
    }

    // If metadata signatures consume all subheaders but there is room for at least one row,
    // treat as MIX data page to avoid scanning large metadata tails.
    let integer_size = match format {
        Format::Bit64 => 8,
        Format::Bit32 => 4,
    };
    let data_start = mix_page_data_start(
        page_buffer,
        sas_release,
        page_bit_offset,
        page_header.subheader_count as usize,
        integer_size,
    );
    page_length >= data_start.saturating_add(row_length)
}

fn is_mix_data_subheader(subheader: &PageSubheader, page_buffer: &[u8], row_length: usize) -> bool {
    // a reference to a row SAS moved to another page is read in this page's place
    if subheader.compression == 3 {
        return true;
    }
    if subheader.compression != 0 && subheader.compression != 4 {
        return false;
    }
    if subheader.subheader_type != 1 {
        return false;
    }
    if subheader.length == 0 || subheader.length > row_length {
        return false;
    }

    let signature = if subheader.offset + 8 <= page_buffer.len() {
        &page_buffer[subheader.offset..subheader.offset + 8]
    } else if subheader.offset + 4 <= page_buffer.len() {
        &page_buffer[subheader.offset..subheader.offset + 4]
    } else {
        return false;
    };

    if is_metadata_signature_or_pad(signature) {
        return false;
    }

    if subheader.length == row_length {
        // Full-row entries are strong evidence for MIX data payloads.
        return true;
    }

    // Small rows can still be compressed fragments.
    true
}

fn is_metadata_signature_or_pad(sig: &[u8]) -> bool {
    if sig.len() < 4 {
        return false;
    }

    if matches!(
        &sig[..4],
        [0x00, 0xFC, 0xFF, 0xFF] | [0xFF, 0xFF, 0xFC, 0x00]
    ) {
        return true;
    }

    is_known_metadata_signature(sig)
}

fn page_has_data_subheaders(
    subheaders: &[PageSubheader],
    page_buffer: &[u8],
    row_length: usize,
) -> bool {
    subheaders
        .iter()
        .any(|sub| is_mix_data_subheader(sub, page_buffer, row_length))
}

fn is_metadata_page_type(page_header: &PageHeader) -> bool {
    page_header.page_type.has_subheaders()
}

/// A column's display format as text, written the way SAS writes it (and
/// ReadStat, and so haven >= 2.6.1): `NAMEw.d`, `NAMEw.` or `NAME.`, where the
/// name may be empty (SAS's `w.d`). None when the name, width and decimals are
/// all unset. A name that already has a period and no width or decimals is
/// one that older ReadStat writers stored whole (e.g. `YYMMDD10.`) and is kept
/// as it is. Decimals without a width, which ReadStat rejects, are kept too
/// (`NAME.2`) rather than failing the read over a display format.
fn sas_format(name: &str, width: u16, decimals: u16) -> Option<String> {
    if width == 0 && decimals == 0 {
        if name.is_empty() {
            return None;
        }
        if name.contains('.') {
            return Some(name.to_string());
        }
    }
    let width = if width > 0 {
        width.to_string()
    } else {
        String::new()
    };
    let decimals = if decimals > 0 {
        decimals.to_string()
    } else {
        String::new()
    };
    Some(format!("{name}{width}.{decimals}"))
}

/// Helper struct for building metadata incrementally
struct MetadataBuilder {
    encoding: &'static encoding_rs::Encoding,
    encoding_byte: u8,
    row_count: Option<usize>,
    deleted_row_count: Option<usize>,
    row_length: Option<usize>,
    mix_page_row_count: Option<usize>,
    column_count: Option<usize>,
    col_count_p1: Option<usize>,
    col_count_p2: Option<usize>,
    compression: Compression,
    creator: String,
    creator_proc: String,
    lcs: usize,                      // length of creator string (from row_size subheader)
    lcp: usize,                      // length of creator_proc string (from row_size subheader)
    file_label_ref: Option<TextRef>, // dataset label (from row_size subheader)
    column_texts: Vec<Vec<u8>>,      // Keep as bytes to preserve offset indexing
    column_name_entries: Vec<ColumnNameEntry>,
    column_attr_entries: Vec<ColumnAttrEntry>,
    format_label_entries: Vec<ColumnFormatLabelEntry>,
    /// What building the metadata works around, for `Metadata::opened`.
    opened: crate::Diagnostics,
}

#[derive(Default, Clone)]
struct ColumnBuilder {
    name: String,
    label: String,
    format: String,
    format_width: u16,
    format_decimals: u16,
    col_type: ColumnType,
    offset: usize,
    length: usize,
}

#[derive(Clone, Copy, Debug)]
struct ColumnNameEntry {
    text_idx: usize,
    offset: usize,
    length: usize,
}

#[derive(Clone, Copy, Debug)]
struct ColumnAttrEntry {
    offset: usize,
    length: usize,
    col_type: ColumnType,
}

/// Where a string lives in the column-text blocks.
#[derive(Clone, Copy, Debug)]
struct TextRef {
    idx: usize,
    offset: usize,
    length: usize,
}

#[derive(Clone, Copy, Debug)]
struct ColumnFormatLabelEntry {
    format_width: u16,
    format_decimals: u16,
    format_idx: usize,
    format_offset: usize,
    format_length: usize,
    label_idx: usize,
    label_offset: usize,
    label_length: usize,
}

impl MetadataBuilder {
    fn new(encoding_byte: u8) -> Self {
        Self {
            encoding: encoding::get_encoding(encoding_byte),
            encoding_byte,
            row_count: None,
            deleted_row_count: None,
            row_length: None,
            mix_page_row_count: None,
            column_count: None,
            col_count_p1: None,
            col_count_p2: None,
            compression: Compression::None,
            creator: String::new(),
            creator_proc: String::new(),
            lcs: 0,
            lcp: 0,
            file_label_ref: None,
            column_texts: Vec::new(),
            column_name_entries: Vec::new(),
            column_attr_entries: Vec::new(),
            format_label_entries: Vec::new(),
            opened: crate::Diagnostics::new(),
        }
    }

    fn process_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        if subheader.compression != 0 {
            return Ok(());
        }

        let mut signature = buf.get_u32(subheader.offset)?;
        if matches!(format, Format::Bit64) && signature == 0xFFFF_FFFF {
            if let Ok(sig2) = buf.get_u32(subheader.offset + 4) {
                signature = sig2;
            }
        }

        if signature == SAS_SUBHEADER_SIGNATURE_ROW_SIZE {
            self.process_row_size_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COLUMN_SIZE {
            self.process_column_size_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COLUMN_TEXT {
            self.process_column_text_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COLUMN_NAME {
            self.process_column_name_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COLUMN_ATTRS {
            self.process_column_attributes_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COLUMN_FORMAT {
            self.process_format_and_label_subheader(buf, subheader, format)?;
        } else if signature == SAS_SUBHEADER_SIGNATURE_COUNTS
            || signature == SAS_SUBHEADER_SIGNATURE_COLUMN_LIST
            || (signature & SAS_SUBHEADER_SIGNATURE_COLUMN_MASK)
                == SAS_SUBHEADER_SIGNATURE_COLUMN_MASK
        {
            // Recognized but unused subheaders.
        }

        Ok(())
    }

    fn process_row_size_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let offset = subheader.offset;
        let integer_size = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // Read fields at correct offsets based on integer_size
        let row_length = buf.get_integer(offset + 5 * integer_size, format)? as usize;
        self.row_length = Some(row_length);

        let row_count = buf.get_integer(offset + 6 * integer_size, format)? as usize;
        self.row_count = Some(row_count);
        let deleted_row_count = buf.get_integer(offset + 7 * integer_size, format)? as usize;
        self.deleted_row_count = Some(deleted_row_count);

        let col_count_p1 = buf.get_integer(offset + 9 * integer_size, format)? as usize;
        let col_count_p2 = buf.get_integer(offset + 10 * integer_size, format)? as usize;
        self.col_count_p1 = Some(col_count_p1);
        self.col_count_p2 = Some(col_count_p2);
        let mix_page_row_count = buf.get_integer(offset + 15 * integer_size, format)? as usize;
        self.mix_page_row_count = Some(mix_page_row_count);

        // NOTE: C++ code does NOT set column_count here!
        // It only stores col_count_p1 and col_count_p2 for reference.
        // The actual column_count should ONLY be set by COLUMN_SIZE subheader.

        // Read lcs and lcp for creator_proc extraction (C++ offsets: 64-bit=682/706, 32-bit=354/378)
        let (lcs_off, lcp_off) = match format {
            Format::Bit64 => (682usize, 706usize),
            Format::Bit32 => (354usize, 378usize),
        };
        if let Ok(lcs) = buf.get_u16(offset + lcs_off) {
            self.lcs = lcs as usize;
        }
        if let Ok(lcp) = buf.get_u16(offset + lcp_off) {
            self.lcp = lcp as usize;
        }

        // The dataset label's text reference sits 130 bytes before the end of
        // this subheader, as ReadStat reads it.
        if let Some(label_at) = (offset + subheader.length).checked_sub(130) {
            if let (Ok(idx), Ok(text_offset), Ok(length)) = (
                buf.get_u16(label_at),
                buf.get_u16(label_at + 2),
                buf.get_u16(label_at + 4),
            ) {
                self.file_label_ref = (length > 0).then_some(TextRef {
                    idx: idx as usize,
                    offset: text_offset as usize,
                    length: length as usize,
                });
            }
        }

        Ok(())
    }

    fn process_column_size_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let offset = subheader.offset;
        let integer_size = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // C++ code: buf.get_uinteger(_subheader.offset + integer_size)
        let column_count = buf.get_integer(offset + integer_size, format)? as usize;
        self.column_count = Some(column_count);

        Ok(())
    }

    fn process_column_text_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let offset = subheader.offset;
        let signature_len = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // Read remainder (for parity with ReadStat) but do not use as the text length.
        // ReadStat copies the entire subheader payload: len - signature_len.
        let _remainder = buf.get_u16(offset + signature_len)? as usize;
        let text_len = subheader.length.saturating_sub(signature_len);

        if text_len > 0 {
            // Text starts at offset + signature_len and spans the full payload.
            let text_offset = offset + signature_len;
            let text_bytes = buf.get_bytes(text_offset, text_len)?;

            // Check for compression signatures (these are ASCII so no encoding needed)
            if text_bytes
                .windows(COMPRESSION_SIGNATURE_RLE.len())
                .any(|w| w == COMPRESSION_SIGNATURE_RLE.as_bytes())
            {
                self.compression = Compression::Rle;
            } else if text_bytes
                .windows(COMPRESSION_SIGNATURE_RDC.len())
                .any(|w| w == COMPRESSION_SIGNATURE_RDC.as_bytes())
            {
                self.compression = Compression::Rdc;
            }

            // On the first column text subheader, extract creator/creator_proc.
            // Matches C++ logic: read compression string at compression_offset,
            // then pick creator_proc location based on compression type.
            if self.column_texts.is_empty() && (self.lcs > 0 || self.lcp > 0) {
                let comp_off = match format {
                    Format::Bit64 => 20usize,
                    Format::Bit32 => 16usize,
                };
                // Read the 8-byte compression string at compression_offset
                let comp_str = buf.get_string(offset + comp_off, 8).unwrap_or_default();
                let comp_str = comp_str.trim_end_matches('\0').trim();
                if comp_str.is_empty() {
                    // No compression: creator_proc at comp_off + 16, length lcp
                    self.lcs = 0;
                    if self.lcp > 0 {
                        if let Ok(s) = buf.get_string(offset + comp_off + 16, self.lcp) {
                            self.creator_proc = s.trim_end_matches('\0').trim().to_string();
                        }
                    }
                } else if comp_str == COMPRESSION_SIGNATURE_RLE.trim()
                    || comp_str.contains("SASYZCRL")
                {
                    // RLE: creator_proc at comp_off + 24, length lcp
                    if self.lcp > 0 {
                        if let Ok(s) = buf.get_string(offset + comp_off + 24, self.lcp) {
                            self.creator_proc = s.trim_end_matches('\0').trim().to_string();
                        }
                    }
                } else if self.lcs > 0 {
                    // Other compression: creator at comp_off, length lcs
                    self.lcp = 0;
                    if let Ok(s) = buf.get_string(offset + comp_off, self.lcs) {
                        self.creator = s.trim_end_matches('\0').trim().to_string();
                    }
                }
            }

            // Store raw bytes for later use by column names/labels
            // We'll decode them when extracting individual strings
            self.column_texts.push(text_bytes.to_vec());
        }

        Ok(())
    }

    fn process_column_name_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let offset = subheader.offset;
        let integer_size = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // C++ code: loop starts at offset + integer_size + 8
        // loop increment is fixed 8 bytes, NOT integer_size
        let offset_max = offset + subheader.length - 12 - integer_size;
        let mut entry_offset = offset + integer_size + 8;
        while entry_offset <= offset_max {
            let text_idx = buf.get_u16(entry_offset)? as usize; // Index into column_texts
            let name_offset = buf.get_u16(entry_offset + 2)? as usize;
            let name_len = buf.get_u16(entry_offset + 4)? as usize;

            // Keep entry order even when name_len is 0 to preserve column alignment
            self.column_name_entries.push(ColumnNameEntry {
                text_idx,
                offset: name_offset,
                length: name_len,
            });

            entry_offset += 8; // Fixed 8-byte increment
        }

        Ok(())
    }

    fn process_column_attributes_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let offset = subheader.offset;
        let integer_size = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // C++ code: loop starts at offset + integer_size + 8
        // loop increment is integer_size + 8
        let offset_max = offset + subheader.length - 12 - integer_size;
        let mut entry_offset = offset + integer_size + 8;
        while entry_offset <= offset_max {
            let col_offset = buf.get_integer(entry_offset, format)? as usize;
            let col_length = buf.get_u32(entry_offset + integer_size)? as usize;
            let col_type_byte = buf.get_u8(entry_offset + integer_size + 6)?; // C++ uses +6, not +4

            let col_type = if col_type_byte == 1 {
                ColumnType::Numeric
            } else {
                ColumnType::Character
            };

            self.column_attr_entries.push(ColumnAttrEntry {
                offset: col_offset,
                length: col_length,
                col_type,
            });

            entry_offset += integer_size + 8; // Format-dependent increment
        }

        Ok(())
    }

    fn process_format_and_label_subheader(
        &mut self,
        buf: &Buffer,
        subheader: &PageSubheader,
        format: Format,
    ) -> Result<()> {
        let integer_size = match format {
            Format::Bit64 => 8,
            Format::Bit32 => 4,
        };

        // C++ code: offset = _subheader.offset + 3 * integer_size
        let base_offset = subheader.offset + 3 * integer_size;

        // Display format width and decimals (e.g. 12 and 2 for BEST12.2).
        let format_width = buf.get_u16(base_offset)?;
        let format_decimals = buf.get_u16(base_offset + 2)?;

        // Read format information
        let format_idx = buf.get_u16(base_offset + 22)? as usize;
        let format_offset = buf.get_u16(base_offset + 24)? as usize;
        let format_length = buf.get_u16(base_offset + 26)? as usize;

        // Read label information
        let label_idx = buf.get_u16(base_offset + 28)? as usize;
        let label_offset = buf.get_u16(base_offset + 30)? as usize;
        let label_length = buf.get_u16(base_offset + 32)? as usize;

        self.format_label_entries.push(ColumnFormatLabelEntry {
            format_width,
            format_decimals,
            format_idx,
            format_offset,
            format_length,
            label_idx,
            label_offset,
            label_length,
        });

        Ok(())
    }

    /// Returns true if we have enough metadata to produce a correct result without
    /// needing to read further pages (e.g. AMD pages after data pages).
    /// Used by the fast path to decide whether to trust early-stop results.
    fn is_complete(&self) -> bool {
        // Must have the basic row-level metadata.
        if self.row_count.is_none() || self.row_length.is_none() {
            return false;
        }
        // Must know the column count.
        let Some(expected) = self.resolve_column_count() else {
            return false;
        };
        if expected == 0 {
            return true;
        }
        // Must have a full set of name and attribute entries.
        // Partial entries mean some column subheaders are on pages we haven't read.
        if self.column_name_entries.len() < expected || self.column_attr_entries.len() < expected {
            return false;
        }
        // Every text block that a name/format/label points to must already be
        // loaded. A column-text subheader can live on an AMD page after the
        // data pages; if we stopped before it, text lookups would silently fall
        // back to the wrong block and yield empty or garbled names.
        let loaded = self.column_texts.len();
        let names_ok = self
            .column_name_entries
            .iter()
            .all(|e| e.length == 0 || e.text_idx < loaded);
        let formats_ok = self.format_label_entries.iter().all(|e| {
            (e.format_length == 0 || e.format_idx < loaded)
                && (e.label_length == 0 || e.label_idx < loaded)
        });
        names_ok && formats_ok
    }

    fn resolve_column_count(&self) -> Option<usize> {
        if let Some(count) = self.column_count {
            return Some(count);
        }
        if let (Some(p1), Some(p2)) = (self.col_count_p1, self.col_count_p2) {
            return Some(p1 + p2);
        }
        let derived = self
            .column_name_entries
            .len()
            .max(self.column_attr_entries.len())
            .max(self.format_label_entries.len());
        if derived > 0 {
            Some(derived)
        } else {
            None
        }
    }

    fn trim_column_text_bytes(bytes: &[u8], trim_start: bool) -> &[u8] {
        let mut start = 0usize;
        let mut end = bytes.len();

        // Trim leading ASCII whitespace (only for bytes <= 0x7F)
        while trim_start && start < end {
            let b = bytes[start];
            if b <= 0x7F && (b as char).is_ascii_whitespace() {
                start += 1;
            } else {
                break;
            }
        }

        // Trim trailing ASCII whitespace (only for bytes <= 0x7F)
        while end > start {
            let b = bytes[end - 1];
            if b <= 0x7F && (b as char).is_ascii_whitespace() {
                end -= 1;
            } else {
                break;
            }
        }

        // Trim trailing non-printable ASCII (includes NULs)
        while end > start {
            let b = bytes[end - 1];
            if b < 32 {
                end -= 1;
            } else {
                break;
            }
        }

        &bytes[start..end]
    }

    /// Labels keep leading spaces, like ReadStat (and so haven); names and
    /// formats don't (`trim_start`).
    /// The text of `column` (0-based; `None` for the file label).
    fn extract_text_from_text_block(
        &self,
        column: Option<usize>,
        text_idx: usize,
        offset: usize,
        length: usize,
        trim_start: bool,
    ) -> Result<String> {
        // C++ code: get_column_text_substr uses text_idx to index into column_texts,
        // and falls back to the last block if idx is out of range.
        if self.column_texts.is_empty() {
            return Ok(String::new());
        }
        let idx = if text_idx < self.column_texts.len() {
            text_idx
        } else {
            if length > 0 {
                let kind = crate::WarningKind::ColumnTextOutOfRange;
                match column {
                    Some(column) => self.opened.warn(kind, column + 1),
                    None => self.opened.add(kind, 1),
                }
            }
            self.column_texts.len().saturating_sub(1)
        };
        let text_bytes = &self.column_texts[idx];
        let text_len = text_bytes.len();

        // Bounds check
        let offset = offset.min(text_len);
        let length = length.min(text_len.saturating_sub(offset));

        if length == 0 {
            return Ok(String::new());
        }

        let extracted_bytes = &text_bytes[offset..offset + length];
        let trimmed_bytes = Self::trim_column_text_bytes(extracted_bytes, trim_start);
        if trimmed_bytes.is_empty() {
            return Ok(String::new());
        }

        // Decode using the file's encoding
        let decoded = encoding::decode_string(trimmed_bytes, self.encoding_byte, self.encoding);
        Ok(decoded)
    }

    fn build(self) -> Result<Metadata> {
        let resolved_column_count = self.resolve_column_count();
        let total_row_count = self.row_count.ok_or(Error::MissingMetadata)?;
        let deleted_row_count = self.deleted_row_count.unwrap_or(0);
        if deleted_row_count > total_row_count {
            return Err(Error::ParseError(format!(
                "header records {deleted_row_count} deleted rows but only {total_row_count} rows"
            )));
        }
        let row_count = total_row_count - deleted_row_count;
        let row_length = self.row_length.ok_or(Error::MissingMetadata)?;
        let column_count = resolved_column_count.ok_or(Error::MissingMetadata)?;
        let mix_page_row_count = self.mix_page_row_count.unwrap_or(total_row_count);

        let mut columns = vec![ColumnBuilder::default(); column_count];

        for (idx, entry) in self
            .column_name_entries
            .iter()
            .enumerate()
            .take(column_count)
        {
            let name = self.extract_text_from_text_block(
                Some(idx),
                entry.text_idx,
                entry.offset,
                entry.length,
                true,
            )?;
            columns[idx].name = name;
        }

        for (idx, entry) in self
            .column_attr_entries
            .iter()
            .enumerate()
            .take(column_count)
        {
            columns[idx].offset = entry.offset;
            columns[idx].length = entry.length;
            columns[idx].col_type = entry.col_type;
        }

        for (idx, entry) in self
            .format_label_entries
            .iter()
            .enumerate()
            .take(column_count)
        {
            let format = self.extract_text_from_text_block(
                Some(idx),
                entry.format_idx,
                entry.format_offset,
                entry.format_length,
                true,
            )?;
            let label = self.extract_text_from_text_block(
                Some(idx),
                entry.label_idx,
                entry.label_offset,
                entry.label_length,
                false,
            )?;
            columns[idx].format = format;
            columns[idx].format_width = entry.format_width;
            columns[idx].format_decimals = entry.format_decimals;
            columns[idx].label = label;
        }

        let mut acc = crate::metadata_df::MetadataAccumulator::with_capacity(column_count);
        let mut built_columns: Vec<Column> = Vec::with_capacity(column_count);
        for (i, cb) in columns.into_iter().enumerate() {
            let label = if cb.label.is_empty() {
                None
            } else {
                Some(cb.label.clone())
            };
            // Like ReadStat (and so haven): e.g. BEST12., COMMA10.2, DATE.,
            // or 12. for SAS's nameless w.d format.
            let format = sas_format(&cb.format, cb.format_width, cb.format_decimals);
            acc.push(cb.name.clone(), label, format, None, None, None);
            let str_width = if cb.col_type == crate::sas::types::ColumnType::Character {
                Some(cb.length as i32)
            } else {
                None
            };
            acc.set_string_width_bytes(i, str_width);
            built_columns.push(Column {
                name: cb.name,
                format: cb.format,
                col_type: cb.col_type,
                offset: cb.offset,
                length: cb.length,
            });
        }
        let columns = built_columns;

        let metadata_df = acc
            .into_dataframe()
            .map_err(|e| Error::ParseError(e.to_string()))?;
        let file_label = match self.file_label_ref {
            Some(r) => self.extract_text_from_text_block(None, r.idx, r.offset, r.length, false)?,
            None => String::new(),
        };

        if let Some(kind) = encoding::unsupported_encoding(self.encoding_byte) {
            self.opened.add(kind, 1);
        }

        Ok(Metadata {
            compression: self.compression,
            row_count,
            total_row_count,
            deleted_row_count,
            row_length,
            mix_page_row_count,
            column_count,
            columns,
            metadata_df,
            creator: self.creator,
            creator_proc: self.creator_proc,
            file_label,
            encoding_byte: self.encoding_byte,
            page_index: Vec::new(),
            diagnostics: None,
            opened: self.opened.take(),
        })
    }
}

const SAS_SUBHEADER_SIGNATURE_ROW_SIZE: u32 = 0xF7F7_F7F7;
const SAS_SUBHEADER_SIGNATURE_COLUMN_SIZE: u32 = 0xF6F6_F6F6;
const SAS_SUBHEADER_SIGNATURE_COUNTS: u32 = 0xFFFF_FC00;
const SAS_SUBHEADER_SIGNATURE_COLUMN_FORMAT: u32 = 0xFFFF_FBFE;
const SAS_SUBHEADER_SIGNATURE_COLUMN_MASK: u32 = 0xFFFF_FFF8;
const SAS_SUBHEADER_SIGNATURE_COLUMN_ATTRS: u32 = 0xFFFF_FFFC;
const SAS_SUBHEADER_SIGNATURE_COLUMN_TEXT: u32 = 0xFFFF_FFFD;
const SAS_SUBHEADER_SIGNATURE_COLUMN_LIST: u32 = 0xFFFF_FFFE;
const SAS_SUBHEADER_SIGNATURE_COLUMN_NAME: u32 = 0xFFFF_FFFF;

#[cfg(test)]
mod tests {
    use super::sas_format;

    #[test]
    fn formats_end_in_a_period_unless_they_have_decimals() {
        assert_eq!(sas_format("COMMA", 10, 2).as_deref(), Some("COMMA10.2"));
        assert_eq!(sas_format("BEST", 12, 0).as_deref(), Some("BEST12."));
        assert_eq!(sas_format("$", 6, 0).as_deref(), Some("$6."));
        assert_eq!(sas_format("DATE", 0, 0).as_deref(), Some("DATE."));
    }

    #[test]
    fn a_width_without_a_name_is_a_format() {
        assert_eq!(sas_format("", 12, 0).as_deref(), Some("12."));
        assert_eq!(sas_format("", 8, 2).as_deref(), Some("8.2"));
    }

    #[test]
    fn a_name_stored_with_its_period_is_kept() {
        assert_eq!(sas_format("YYMMDD10.", 0, 0).as_deref(), Some("YYMMDD10."));
        assert_eq!(sas_format("BEST.", 0, 0).as_deref(), Some("BEST."));
    }

    #[test]
    fn decimals_without_a_width_are_kept() {
        assert_eq!(sas_format("COMMA", 0, 2).as_deref(), Some("COMMA.2"));
    }

    #[test]
    fn no_name_width_or_decimals_is_no_format() {
        assert_eq!(sas_format("", 0, 0), None);
    }
}
