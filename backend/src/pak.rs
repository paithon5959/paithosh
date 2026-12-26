use std::collections::HashSet;
use std::env;
use std::fs::{self, File};
use std::io::{self, BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::{MetadataExt, PermissionsExt, symlink};
use std::path::{Component, Path, PathBuf};

use crc32fast::Hasher as CrcHasher;
use flate2::Compression;
use flate2::read::DeflateDecoder;
use flate2::write::DeflateEncoder;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::util::{
    dos_datetime_from_unix, format_iso_offset, format_timestamp_compact, local_time_from_unix,
    local_time_now, unix_now_secs,
};

const MANIFEST_NAME: &str = ".paithosh-pak.json";
const EXCLUDE_DIRS: &[&str] = &[
    "node_modules",
    ".cache",
    "target",
    "__pycache__",
    ".venv",
    "venv",
    "Cache",
    "Cache_Data",
    "Code Cache",
    "GPUCache",
    "DawnCache",
    "ShaderCache",
    "CachedData",
    "Trash",
];

const LFH_SIG: u32 = 0x0403_4b50;
const DD_SIG: u32 = 0x0807_4b50;
const CD_SIG: u32 = 0x0201_4b50;
const EOCD_SIG: u32 = 0x0605_4b50;
const ZIP64_EOCD_SIG: u32 = 0x0606_4b50;
const ZIP64_LOC_SIG: u32 = 0x0706_4b50;
const S_IFMT: u32 = 0o170000;
const S_IFLNK: u32 = 0o120000;
const S_IFREG: u32 = 0o100000;
const S_IFDIR: u32 = 0o040000;
const MAX_CD_BYTES: u64 = 64 * 1024 * 1024;

#[derive(Debug, Clone)]
struct ZipEntryMeta {
    filename: String,
    compression_method: u16,
    crc32: u32,
    comp_size: u64,
    uncomp_size: u64,
    external_attr: u32,
    local_header_offset: u64,
    has_data_descriptor: bool,
}

impl ZipEntryMeta {
    fn unix_type(&self) -> u32 {
        (self.external_attr >> 16) & S_IFMT
    }

    fn is_symlink(&self) -> bool {
        self.unix_type() == S_IFLNK
    }

    fn is_dir(&self) -> bool {
        self.filename.ends_with('/') || self.unix_type() == S_IFDIR
    }
}

struct PakZipReader {
    file: File,
    entries: Vec<ZipEntryMeta>,
}

fn rd_u16(b: &[u8]) -> u16 {
    u16::from_le_bytes([b[0], b[1]])
}

fn rd_u32(b: &[u8]) -> u32 {
    u32::from_le_bytes([b[0], b[1], b[2], b[3]])
}

fn rd_u64(b: &[u8]) -> u64 {
    u64::from_le_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]])
}

impl PakZipReader {
    fn open(path: &Path) -> Result<Self, String> {
        let mut file = File::open(path).map_err(|e| e.to_string())?;
        let file_len = file.metadata().map_err(|e| e.to_string())?.len();
        if file_len < 22 {
            return Err("File is not a zip file".to_string());
        }

        let search_len = file_len.min(65535 + 22) as usize;
        let search_start = file_len - (search_len as u64);
        file.seek(SeekFrom::Start(search_start)).map_err(|e| e.to_string())?;
        let mut tail = vec![0u8; search_len];
        file.read_exact(&mut tail).map_err(|e| e.to_string())?;

        let mut eocd_rel: Option<usize> = None;
        if search_len >= 22 {
            for pos in (0..=search_len - 22).rev() {
                if &tail[pos..pos + 4] == b"PK\x05\x06" {
                    let comment_len = rd_u16(&tail[pos + 20..pos + 22]) as usize;
                    if pos + 22 + comment_len == search_len {
                        eocd_rel = Some(pos);
                        break;
                    }
                }
            }
        }
        let Some(eocd_pos) = eocd_rel else {
            return Err("File is not a zip file".to_string());
        };
        let eocd = &tail[eocd_pos..];
        let mut total_entries = u64::from(rd_u16(&eocd[10..12]));
        let mut cd_size = u64::from(rd_u32(&eocd[12..16]));
        let mut cd_offset = u64::from(rd_u32(&eocd[16..20]));

        if eocd_pos >= 20 && &tail[eocd_pos - 20..eocd_pos - 16] == b"PK\x06\x07" {
            let z64_eocd_off = rd_u64(&tail[eocd_pos - 12..eocd_pos - 4]);
            if z64_eocd_off.checked_add(56).is_some_and(|end| end <= file_len) {
                file.seek(SeekFrom::Start(z64_eocd_off)).map_err(|e| e.to_string())?;
                let mut z64 = [0u8; 56];
                file.read_exact(&mut z64).map_err(|e| e.to_string())?;
                if rd_u32(&z64[0..4]) == ZIP64_EOCD_SIG {
                    total_entries = rd_u64(&z64[32..40]);
                    cd_size = rd_u64(&z64[40..48]);
                    cd_offset = rd_u64(&z64[48..56]);
                }
            }
        }

        if cd_size > MAX_CD_BYTES {
            return Err("Central directory too large".to_string());
        }
        if !cd_offset.checked_add(cd_size).is_some_and(|end| end <= file_len) {
            return Err("Truncated central directory".to_string());
        }
        file.seek(SeekFrom::Start(cd_offset)).map_err(|e| e.to_string())?;
        let mut cd = vec![0u8; cd_size as usize];
        file.read_exact(&mut cd).map_err(|e| e.to_string())?;

        let mut entries = Vec::with_capacity(total_entries.min(65536) as usize);
        let mut off = 0usize;
        while off < cd.len() {
            if off + 46 > cd.len() || rd_u32(&cd[off..off + 4]) != CD_SIG {
                return Err("Bad central directory entry".to_string());
            }
            let flags = rd_u16(&cd[off + 8..off + 10]);
            let method = rd_u16(&cd[off + 10..off + 12]);
            let crc32 = rd_u32(&cd[off + 16..off + 20]);
            let mut comp_size = u64::from(rd_u32(&cd[off + 20..off + 24]));
            let mut uncomp_size = u64::from(rd_u32(&cd[off + 24..off + 28]));
            let name_len = rd_u16(&cd[off + 28..off + 30]) as usize;
            let extra_len = rd_u16(&cd[off + 30..off + 32]) as usize;
            let comment_len = rd_u16(&cd[off + 32..off + 34]) as usize;
            let external_attr = rd_u32(&cd[off + 38..off + 42]);
            let mut lfh_offset = u64::from(rd_u32(&cd[off + 42..off + 46]));

            let meta_end = off + 46 + name_len + extra_len + comment_len;
            if meta_end > cd.len() {
                return Err("Central directory entry out of bounds".to_string());
            }
            let filename = String::from_utf8_lossy(&cd[off + 46..off + 46 + name_len]).into_owned();
            let extra = &cd[off + 46 + name_len..off + 46 + name_len + extra_len];

            let mut eoff = 0usize;
            while eoff + 4 <= extra.len() {
                let tag = rd_u16(&extra[eoff..eoff + 2]);
                let sz = rd_u16(&extra[eoff + 2..eoff + 4]) as usize;
                if eoff + 4 + sz > extra.len() {
                    break;
                }
                if tag == 0x0001 {
                    let zdata = &extra[eoff + 4..eoff + 4 + sz];
                    let mut zoff = 0usize;
                    if uncomp_size == 0xffff_ffff && zoff + 8 <= zdata.len() {
                        uncomp_size = rd_u64(&zdata[zoff..zoff + 8]);
                        zoff += 8;
                    }
                    if comp_size == 0xffff_ffff && zoff + 8 <= zdata.len() {
                        comp_size = rd_u64(&zdata[zoff..zoff + 8]);
                        zoff += 8;
                    }
                    if lfh_offset == 0xffff_ffff && zoff + 8 <= zdata.len() {
                        lfh_offset = rd_u64(&zdata[zoff..zoff + 8]);
                    }
                }
                eoff += 4 + sz;
            }

            entries.push(ZipEntryMeta {
                filename,
                compression_method: method,
                crc32,
                comp_size,
                uncomp_size,
                external_attr,
                local_header_offset: lfh_offset,
                has_data_descriptor: (flags & 0x0008) != 0,
            });
            off = meta_end;
        }

        if entries.len() as u64 != total_entries {
            return Err("Central directory count mismatch".to_string());
        }

        Ok(Self { file, entries })
    }

    fn data_offset(&mut self, entry: &ZipEntryMeta) -> Result<u64, String> {
        self.file
            .seek(SeekFrom::Start(entry.local_header_offset))
            .map_err(|e| e.to_string())?;
        let mut lfh = [0u8; 30];
        self.file.read_exact(&mut lfh).map_err(|e| e.to_string())?;
        if rd_u32(&lfh[0..4]) != LFH_SIG {
            return Err(format!("Bad local header for {}", entry.filename));
        }
        let name_len = u64::from(rd_u16(&lfh[26..28]));
        let extra_len = u64::from(rd_u16(&lfh[28..30]));
        entry
            .local_header_offset
            .checked_add(30)
            .and_then(|v| v.checked_add(name_len))
            .and_then(|v| v.checked_add(extra_len))
            .ok_or_else(|| format!("Local header offset overflow for {}", entry.filename))
    }

    fn read_entry_bytes(&mut self, entry: &ZipEntryMeta) -> Result<Vec<u8>, String> {
        let mut out = Vec::with_capacity(entry.uncomp_size.min(64 * 1024 * 1024) as usize);
        self.stream_entry_to(entry, &mut out)?;
        Ok(out)
    }

    fn stream_entry_to<W: Write>(&mut self, entry: &ZipEntryMeta, dest: &mut W) -> Result<(), String> {
        let data_off = self.data_offset(entry)?;
        self.file.seek(SeekFrom::Start(data_off)).map_err(|e| e.to_string())?;

        struct CrcSink<'a, W: Write> {
            inner: &'a mut W,
            hasher: CrcHasher,
            written: u64,
        }
        impl<'a, W: Write> Write for CrcSink<'a, W> {
            fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
                self.inner.write_all(buf)?;
                self.hasher.update(buf);
                self.written = self.written.saturating_add(buf.len() as u64);
                Ok(buf.len())
            }
            fn flush(&mut self) -> io::Result<()> {
                self.inner.flush()
            }
        }

        let mut sink = CrcSink {
            inner: dest,
            hasher: CrcHasher::new(),
            written: 0,
        };

        let limited = (&mut self.file).take(entry.comp_size);
        let max_out = entry.uncomp_size.saturating_add(1);
        match entry.compression_method {
            0 => {
                let mut reader = BufReader::new(limited).take(max_out);
                io::copy(&mut reader, &mut sink).map_err(|e| e.to_string())?;
            }
            8 => {
                let mut dec = DeflateDecoder::new(limited).take(max_out);
                io::copy(&mut dec, &mut sink).map_err(|e| e.to_string())?;
            }
            m => return Err(format!("Unsupported compression method {m} for {}", entry.filename)),
        }

        if sink.written > entry.uncomp_size {
            return Err(format!("Decompressed size exceeds declared limit for {}", entry.filename));
        }
        let actual_crc = sink.hasher.finalize();
        if actual_crc != entry.crc32 || sink.written != entry.uncomp_size {
            return Err(format!("CRC-32 mismatch for {}", entry.filename));
        }
        Ok(())
    }

    fn test_crc(&mut self) -> Option<String> {
        let snapshot = self.entries.clone();
        let mut sink = io::sink();
        for e in &snapshot {
            if self.stream_entry_to(e, &mut sink).is_err() {
                return Some(e.filename.clone());
            }
        }
        None
    }
}

struct PakZipWriter {
    out: BufWriter<File>,
    entries: Vec<(ZipEntryMeta, u16, u16)>,
    pos: u64,
}

fn dos_datetime_from_mtime(mtime: i64) -> (u16, u16) {
    dos_datetime_from_unix(mtime)
}

impl PakZipWriter {
    fn create(path: &Path) -> io::Result<Self> {
        let f = File::create(path)?;
        Ok(Self {
            out: BufWriter::with_capacity(256 * 1024, f),
            entries: Vec::new(),
            pos: 0,
        })
    }

    fn write_entry_bytes(
        &mut self,
        name: &str,
        data: &[u8],
        compress: bool,
        external_attr: u32,
        dos_time: u16,
        dos_date: u16,
    ) -> io::Result<()> {
        let mut hasher = CrcHasher::new();
        hasher.update(data);
        let crc = hasher.finalize();

        let (method, payload): (u16, Vec<u8>) = if compress {
            let mut enc = DeflateEncoder::new(Vec::new(), Compression::default());
            enc.write_all(data)?;
            (8, enc.finish()?)
        } else {
            (0, data.to_vec())
        };

        self.write_raw_payload(
            name,
            &payload,
            method,
            crc,
            payload.len() as u64,
            data.len() as u64,
            external_attr,
            dos_time,
            dos_date,
        )
    }

    fn write_entry_file(
        &mut self,
        src_path: &Path,
        arcname: &str,
        external_attr: u32,
        dos_time: u16,
        dos_date: u16,
    ) -> io::Result<u64> {
        let mut src = File::open(src_path)?;
        let st = src.metadata()?;
        let uncomp_size = st.len();

        let lfh_offset = self.pos;
        let name_bytes = arcname.as_bytes();
        let flag_utf8: u16 = if arcname.is_ascii() { 0 } else { 0x0800 };
        let needs_z64_sizes = uncomp_size >= 0xffff_fff0;
        let flags: u16 = flag_utf8 | 0x0008; // Data descriptor allows true streaming without seek patching
        let ver_need: u16 = if needs_z64_sizes { 45 } else { 20 };

        let mut lfh = Vec::with_capacity(30 + name_bytes.len());
        lfh.extend_from_slice(&LFH_SIG.to_le_bytes());
        lfh.extend_from_slice(&ver_need.to_le_bytes());
        lfh.extend_from_slice(&flags.to_le_bytes());
        lfh.extend_from_slice(&8u16.to_le_bytes()); // Deflate
        lfh.extend_from_slice(&dos_time.to_le_bytes());
        lfh.extend_from_slice(&dos_date.to_le_bytes());
        lfh.extend_from_slice(&0u32.to_le_bytes()); // crc in DD
        lfh.extend_from_slice(&0u32.to_le_bytes()); // comp in DD
        lfh.extend_from_slice(&0u32.to_le_bytes()); // uncomp in DD
        lfh.extend_from_slice(&(name_bytes.len() as u16).to_le_bytes());
        lfh.extend_from_slice(&0u16.to_le_bytes());
        lfh.extend_from_slice(name_bytes);
        self.out.write_all(&lfh)?;
        self.pos += lfh.len() as u64;

        struct CountingWriter<'a> {
            inner: &'a mut BufWriter<File>,
            written: u64,
        }
        impl<'a> Write for CountingWriter<'a> {
            fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
                self.inner.write_all(buf)?;
                self.written += buf.len() as u64;
                Ok(buf.len())
            }
            fn flush(&mut self) -> io::Result<()> {
                self.inner.flush()
            }
        }

        let mut crc_hasher = CrcHasher::new();
        let mut actual_uncomp = 0u64;
        let comp_size: u64;
        {
            let cw = CountingWriter {
                inner: &mut self.out,
                written: 0,
            };
            let mut enc = DeflateEncoder::new(cw, Compression::default());
            let mut buf = [0u8; 65536];
            loop {
                let n = src.read(&mut buf)?;
                if n == 0 {
                    break;
                }
                crc_hasher.update(&buf[..n]);
                enc.write_all(&buf[..n])?;
                actual_uncomp += n as u64;
            }
            let cw_done = enc.finish()?;
            comp_size = cw_done.written;
        }
        self.pos += comp_size;
        let crc = crc_hasher.finalize();

        let use_z64_dd = actual_uncomp >= 0xffff_ffff || comp_size >= 0xffff_ffff;
        let mut dd = Vec::with_capacity(24);
        dd.extend_from_slice(&DD_SIG.to_le_bytes());
        dd.extend_from_slice(&crc.to_le_bytes());
        if use_z64_dd {
            dd.extend_from_slice(&comp_size.to_le_bytes());
            dd.extend_from_slice(&actual_uncomp.to_le_bytes());
        } else {
            dd.extend_from_slice(&(comp_size as u32).to_le_bytes());
            dd.extend_from_slice(&(actual_uncomp as u32).to_le_bytes());
        }
        self.out.write_all(&dd)?;
        self.pos += dd.len() as u64;

        self.entries.push((
            ZipEntryMeta {
                filename: arcname.to_string(),
                compression_method: 8,
                crc32: crc,
                comp_size,
                uncomp_size: actual_uncomp,
                external_attr,
                local_header_offset: lfh_offset,
                has_data_descriptor: true,
            },
            dos_time,
            dos_date,
        ));
        Ok(actual_uncomp)
    }

    #[allow(clippy::too_many_arguments)]
    fn write_raw_payload(
        &mut self,
        name: &str,
        payload: &[u8],
        method: u16,
        crc: u32,
        comp_size: u64,
        uncomp_size: u64,
        external_attr: u32,
        dos_time: u16,
        dos_date: u16,
    ) -> io::Result<()> {
        let lfh_offset = self.pos;
        let name_bytes = name.as_bytes();
        let flag_utf8: u16 = if name.is_ascii() { 0 } else { 0x0800 };
        let z64_extra_sizes = comp_size >= 0xffff_ffff || uncomp_size >= 0xffff_ffff;
        let ver_need: u16 = if z64_extra_sizes { 45 } else { 20 };

        let mut extra = Vec::new();
        let (lfh_comp, lfh_uncomp) = if z64_extra_sizes {
            extra.extend_from_slice(&0x0001u16.to_le_bytes());
            extra.extend_from_slice(&16u16.to_le_bytes());
            extra.extend_from_slice(&uncomp_size.to_le_bytes());
            extra.extend_from_slice(&comp_size.to_le_bytes());
            (0xffff_ffffu32, 0xffff_ffffu32)
        } else {
            (comp_size as u32, uncomp_size as u32)
        };

        let mut lfh = Vec::with_capacity(30 + name_bytes.len() + extra.len());
        lfh.extend_from_slice(&LFH_SIG.to_le_bytes());
        lfh.extend_from_slice(&ver_need.to_le_bytes());
        lfh.extend_from_slice(&flag_utf8.to_le_bytes());
        lfh.extend_from_slice(&method.to_le_bytes());
        lfh.extend_from_slice(&dos_time.to_le_bytes());
        lfh.extend_from_slice(&dos_date.to_le_bytes());
        lfh.extend_from_slice(&crc.to_le_bytes());
        lfh.extend_from_slice(&lfh_comp.to_le_bytes());
        lfh.extend_from_slice(&lfh_uncomp.to_le_bytes());
        lfh.extend_from_slice(&(name_bytes.len() as u16).to_le_bytes());
        lfh.extend_from_slice(&(extra.len() as u16).to_le_bytes());
        lfh.extend_from_slice(name_bytes);
        lfh.extend_from_slice(&extra);

        self.out.write_all(&lfh)?;
        self.out.write_all(payload)?;
        self.pos += (lfh.len() + payload.len()) as u64;

        self.entries.push((
            ZipEntryMeta {
                filename: name.to_string(),
                compression_method: method,
                crc32: crc,
                comp_size,
                uncomp_size,
                external_attr,
                local_header_offset: lfh_offset,
                has_data_descriptor: false,
            },
            dos_time,
            dos_date,
        ));
        Ok(())
    }

    fn finish(mut self) -> io::Result<()> {
        let cd_offset = self.pos;
        let mut cd_size: u64 = 0;
        let count = self.entries.len() as u64;

        for (e, dos_time, dos_date) in &self.entries {
            let name_bytes = e.filename.as_bytes();
            let flag_utf8: u16 = if e.filename.is_ascii() { 0 } else { 0x0800 };
            let mut z64_vals: Vec<u64> = Vec::new();
            let uncomp_u32 = if e.uncomp_size >= 0xffff_ffff {
                z64_vals.push(e.uncomp_size);
                0xffff_ffff
            } else {
                e.uncomp_size as u32
            };
            let comp_u32 = if e.comp_size >= 0xffff_ffff {
                z64_vals.push(e.comp_size);
                0xffff_ffff
            } else {
                e.comp_size as u32
            };
            let off_u32 = if e.local_header_offset >= 0xffff_ffff {
                z64_vals.push(e.local_header_offset);
                0xffff_ffff
            } else {
                e.local_header_offset as u32
            };

            let mut extra = Vec::new();
            if !z64_vals.is_empty() {
                extra.extend_from_slice(&0x0001u16.to_le_bytes());
                extra.extend_from_slice(&((z64_vals.len() * 8) as u16).to_le_bytes());
                for v in z64_vals {
                    extra.extend_from_slice(&v.to_le_bytes());
                }
            }
            let ver_need: u16 = if extra.is_empty() { 20 } else { 45 };
            let ver_made: u16 = (3 << 8) | ver_need; // UNIX create_system=3

            let mut cd_flags: u16 = flag_utf8;
            if e.has_data_descriptor {
                cd_flags |= 0x0008;
            }
            let mut cdh = Vec::with_capacity(46 + name_bytes.len() + extra.len());
            cdh.extend_from_slice(&CD_SIG.to_le_bytes());
            cdh.extend_from_slice(&ver_made.to_le_bytes());
            cdh.extend_from_slice(&ver_need.to_le_bytes());
            cdh.extend_from_slice(&cd_flags.to_le_bytes());
            cdh.extend_from_slice(&e.compression_method.to_le_bytes());
            cdh.extend_from_slice(&dos_time.to_le_bytes());
            cdh.extend_from_slice(&dos_date.to_le_bytes());
            cdh.extend_from_slice(&e.crc32.to_le_bytes());
            cdh.extend_from_slice(&comp_u32.to_le_bytes());
            cdh.extend_from_slice(&uncomp_u32.to_le_bytes());
            cdh.extend_from_slice(&(name_bytes.len() as u16).to_le_bytes());
            cdh.extend_from_slice(&(extra.len() as u16).to_le_bytes());
            cdh.extend_from_slice(&0u16.to_le_bytes());
            cdh.extend_from_slice(&0u16.to_le_bytes());
            cdh.extend_from_slice(&0u16.to_le_bytes());
            cdh.extend_from_slice(&e.external_attr.to_le_bytes());
            cdh.extend_from_slice(&off_u32.to_le_bytes());
            cdh.extend_from_slice(name_bytes);
            cdh.extend_from_slice(&extra);

            self.out.write_all(&cdh)?;
            cd_size += cdh.len() as u64;
        }

        let need_z64 = count >= 0xffff || cd_size >= 0xffff_ffff || cd_offset >= 0xffff_ffff;
        if need_z64 {
            let z64_eocd_off = cd_offset + cd_size;
            let mut z64 = Vec::with_capacity(56);
            z64.extend_from_slice(&ZIP64_EOCD_SIG.to_le_bytes());
            z64.extend_from_slice(&44u64.to_le_bytes());
            z64.extend_from_slice(&((3u16 << 8) | 45u16).to_le_bytes());
            z64.extend_from_slice(&45u16.to_le_bytes());
            z64.extend_from_slice(&0u32.to_le_bytes());
            z64.extend_from_slice(&0u32.to_le_bytes());
            z64.extend_from_slice(&count.to_le_bytes());
            z64.extend_from_slice(&count.to_le_bytes());
            z64.extend_from_slice(&cd_size.to_le_bytes());
            z64.extend_from_slice(&cd_offset.to_le_bytes());
            self.out.write_all(&z64)?;

            let mut loc = Vec::with_capacity(20);
            loc.extend_from_slice(&ZIP64_LOC_SIG.to_le_bytes());
            loc.extend_from_slice(&0u32.to_le_bytes());
            loc.extend_from_slice(&z64_eocd_off.to_le_bytes());
            loc.extend_from_slice(&1u32.to_le_bytes());
            self.out.write_all(&loc)?;
        }

        let cnt16 = if count >= 0xffff { 0xffff } else { count as u16 };
        let sz32 = if cd_size >= 0xffff_ffff { 0xffff_ffff } else { cd_size as u32 };
        let off32 = if cd_offset >= 0xffff_ffff { 0xffff_ffff } else { cd_offset as u32 };
        let mut eocd = Vec::with_capacity(22);
        eocd.extend_from_slice(&EOCD_SIG.to_le_bytes());
        eocd.extend_from_slice(&0u16.to_le_bytes());
        eocd.extend_from_slice(&0u16.to_le_bytes());
        eocd.extend_from_slice(&cnt16.to_le_bytes());
        eocd.extend_from_slice(&cnt16.to_le_bytes());
        eocd.extend_from_slice(&sz32.to_le_bytes());
        eocd.extend_from_slice(&off32.to_le_bytes());
        eocd.extend_from_slice(&0u16.to_le_bytes());
        self.out.write_all(&eocd)?;
        self.out.flush()?;
        Ok(())
    }
}

fn emit(obj: &Value, code: i32) -> ! {
    println!("{}", serde_json::to_string(obj).unwrap());
    let _ = io::stdout().flush();
    std::process::exit(code);
}

fn fail(msg: &str, extra: Option<&[(&str, Value)]>, code: i32) -> ! {
    let mut map = serde_json::Map::new();
    map.insert("ok".into(), Value::Bool(false));
    map.insert("error".into(), Value::String(msg.to_string()));
    if let Some(kvs) = extra {
        for (k, v) in kvs {
            map.insert((*k).to_string(), v.clone());
        }
    }
    emit(&Value::Object(map), code);
}

fn sha256_file(path: &Path) -> io::Result<String> {
    let mut f = File::open(path)?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 1024 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    let digest = h.finalize();
    Ok(digest.iter().map(|b| format!("{b:02x}")).collect())
}

fn abs_path(p: &str) -> PathBuf {
    let pb = PathBuf::from(p);
    let joined = if pb.is_absolute() {
        pb
    } else {
        env::current_dir().unwrap_or_else(|_| PathBuf::from("/")).join(pb)
    };
    normalize_path(&joined)
}

fn normalize_path(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for comp in path.components() {
        match comp {
            Component::Prefix(p) => out.push(p.as_os_str()),
            Component::RootDir => out.push(Component::RootDir.as_os_str()),
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            Component::Normal(s) => out.push(s),
        }
    }
    out
}

fn is_safe_rel_folder(folder: &str) -> bool {
    if folder.is_empty() || folder.starts_with('/') || folder.starts_with('\\') || folder.contains('\0') {
        return false;
    }
    let norm = folder.replace('\\', "/");
    let parts: Vec<&str> = norm.split('/').filter(|p| !p.is_empty()).collect();
    !parts.is_empty() && !parts.contains(&"..") && !parts.contains(&".")
}

fn posix_normpath(path: &str) -> String {
    let is_abs = path.starts_with('/');
    let mut stack: Vec<&str> = Vec::new();
    for part in path.split('/') {
        if part.is_empty() || part == "." {
            continue;
        }
        if part == ".." {
            if !stack.is_empty() && *stack.last().unwrap() != ".." {
                stack.pop();
            } else if !is_abs {
                stack.push("..");
            }
        } else {
            stack.push(part);
        }
    }
    let joined = stack.join("/");
    if is_abs {
        format!("/{joined}")
    } else if joined.is_empty() {
        ".".to_string()
    } else {
        joined
    }
}

fn validate_symlink_target_within_root(entry_name: &str, target: &str) -> Result<(), String> {
    if target.is_empty() || target.starts_with('/') || target.starts_with('\\') || target.contains('\0') {
        return Err(format!("unsafe symlink target in {entry_name} -> {target}"));
    }
    let norm = entry_name.replace('\\', "/");
    let trimmed_norm = norm.trim_end_matches('/');
    let parent_dir = match trimmed_norm.rfind('/') {
        Some(i) => &trimmed_norm[..i],
        None => "",
    };
    let resolved = if parent_dir.is_empty() {
        posix_normpath(target)
    } else {
        posix_normpath(&format!("{parent_dir}/{target}"))
    };
    if resolved == ".." || resolved.starts_with("../") || resolved.starts_with('/') {
        return Err(format!("escaping symlink {entry_name} -> {target}"));
    }
    Ok(())
}

fn check_zip_entry_safety(entry: &ZipEntryMeta, reader: &mut PakZipReader) -> Result<(), String> {
    let name = &entry.filename;
    if name.is_empty() || name.starts_with('/') || name.starts_with('\\') || name.contains('\0') {
        return Err(format!("unsafe path: {name}"));
    }
    let norm = name.replace('\\', "/");
    let parts: Vec<&str> = norm.split('/').filter(|p| !p.is_empty()).collect();
    if parts.contains(&"..") {
        return Err(format!("path traversal: {name}"));
    }
    let bytes = norm.as_bytes();
    if bytes.len() >= 2 && bytes[1] == b':' && (bytes[0] as char).is_ascii_alphabetic() {
        return Err(format!("drive path: {name}"));
    }
    if entry.is_symlink() {
        let raw = reader
            .read_entry_bytes(entry)
            .map_err(|e| format!("unreadable symlink {name}: {e}"))?;
        let target = String::from_utf8_lossy(&raw).trim_matches('\0').to_string();
        validate_symlink_target_within_root(name, &target)?;
    }
    Ok(())
}

fn summarize_archive(reader: &mut PakZipReader) -> (bool, Option<Value>, Vec<String>, u64, u64, u64) {
    let mut manifest: Option<Value> = None;
    let mut has_manifest = false;
    let mut top_folders: Vec<String> = Vec::new();
    let mut seen_top: HashSet<String> = HashSet::new();
    let mut entry_count: u64 = 0;
    let mut uncompressed: u64 = 0;
    let mut compressed: u64 = 0;

    let snapshot = reader.entries.clone();
    for info in snapshot {
        let name = info.filename.clone();
        if name == MANIFEST_NAME {
            has_manifest = true;
            if let Ok(raw) = reader.read_entry_bytes(&info)
                && let Ok(parsed) = serde_json::from_slice::<Value>(&raw)
                && parsed.is_object()
            {
                manifest = Some(parsed);
            }
            continue;
        }
        if name.ends_with('/') && info.uncomp_size == 0 {
            let top = name.trim_end_matches('/').split('/').next().unwrap_or("");
            if !top.is_empty() && seen_top.insert(top.to_string()) {
                top_folders.push(top.to_string());
            }
            continue;
        }
        entry_count += 1;
        uncompressed += info.uncomp_size;
        compressed += info.comp_size;
        let top = name.split('/').next().unwrap_or("");
        if !top.is_empty() && seen_top.insert(top.to_string()) {
            top_folders.push(top.to_string());
        }
    }

    let folders = if let Some(ref m) = manifest
        && let Some(arr) = m.get("folders").and_then(|v| v.as_array())
        && !arr.is_empty()
    {
        arr.iter()
            .map(|v| match v {
                Value::String(s) => s.clone(),
                other => other.to_string(),
            })
            .collect()
    } else {
        top_folders
    };

    (has_manifest, manifest, folders, entry_count, compressed, uncompressed)
}

fn validate_pak(file_path: &str, run_crc: bool, compute_sha: bool) -> Value {
    let path = abs_path(file_path);
    let path_str = path.to_string_lossy().into_owned();
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let ext_is_pak = path_str.to_lowercase().ends_with(".pak");

    let mut result = json!({
        "ok": false,
        "valid": false,
        "path": path_str,
        "name": name,
        "extIsPak": ext_is_pak,
        "isZip": false,
        "hasManifest": false,
        "manifest": Value::Null,
        "folders": [],
        "entryCount": 0,
        "sizeBytes": 0,
        "compressedBytes": 0,
        "uncompressedBytes": 0,
        "crcOk": if run_crc { Value::Bool(false) } else { Value::Null },
        "badMember": "",
        "sha256": "",
        "unsafePaths": [],
        "skippedCount": 0,
        "skippedSample": [],
        "error": "",
    });

    if !path.is_file() {
        result["error"] = Value::String(format!("File not found: {}", path.display()));
        return result;
    }

    match fs::metadata(&path) {
        Ok(st) => result["sizeBytes"] = json!(st.len()),
        Err(e) => {
            result["error"] = Value::String(format!("Cannot stat file: {e}"));
            return result;
        }
    }

    let mut reader = match PakZipReader::open(&path) {
        Ok(r) => r,
        Err(_) => {
            result["error"] = Value::String("Not a valid ZIP-based .pak archive".to_string());
            return result;
        }
    };

    result["isZip"] = Value::Bool(true);
    let mut unsafe_paths: Vec<String> = Vec::new();
    let snapshot = reader.entries.clone();
    for info in &snapshot {
        if let Err(reason) = check_zip_entry_safety(info, &mut reader) {
            unsafe_paths.push(reason);
        }
    }

    let (has_manifest, manifest, folders, entry_count, comp, uncomp) = summarize_archive(&mut reader);
    result["hasManifest"] = Value::Bool(has_manifest);
    result["folders"] = json!(folders);
    result["entryCount"] = json!(entry_count);
    result["compressedBytes"] = json!(comp);
    result["uncompressedBytes"] = json!(uncomp);
    if let Some(ref m) = manifest {
        let skipped_count = m.get("skipped_count").and_then(|v| v.as_u64()).unwrap_or(0);
        result["skippedCount"] = json!(skipped_count);
        if let Some(arr) = m.get("skipped_sample").and_then(|v| v.as_array()) {
            result["skippedSample"] = Value::Array(arr.clone());
        }
        result["manifest"] = m.clone();
    }

    if run_crc {
        let bad = reader.test_crc();
        result["crcOk"] = Value::Bool(bad.is_none());
        result["badMember"] = Value::String(bad.unwrap_or_default());
    }

    result["unsafePaths"] = json!(unsafe_paths);

    if compute_sha {
        match sha256_file(&path) {
            Ok(h) => result["sha256"] = Value::String(h),
            Err(e) => {
                result["error"] = Value::String(format!("Checksum error: {e}"));
                return result;
            }
        }
    }

    if !unsafe_paths.is_empty() {
        result["error"] = Value::String(format!("Blocked unsafe archive path(s): {}", unsafe_paths[0]));
        return result;
    }
    if run_crc && result["crcOk"] != Value::Bool(true) {
        let bad_member = result["badMember"].as_str().unwrap_or("");
        result["error"] = Value::String(format!("CRC-32 verification failed at entry: {bad_member}"));
        return result;
    }

    result["valid"] = Value::Bool(true);
    result["ok"] = Value::Bool(true);
    result
}

fn free_space_bytes(path: &Path) -> Option<u64> {
    let c_path = std::ffi::CString::new(path.to_string_lossy().as_bytes()).ok()?;
    let mut vfs: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(c_path.as_ptr(), &mut vfs) } == 0 {
        Some((vfs.f_bavail as u64).saturating_mul(vfs.f_frsize as u64))
    } else {
        None
    }
}

fn cmd_create(home: &str, store_dir_arg: &str, exclude_cache: bool, folder_args: &[String]) {
    let home_dir = abs_path(home);
    let store_dir = abs_path(store_dir_arg);

    if !home_dir.is_dir() {
        fail(&format!("Home directory does not exist: {}", home_dir.display()), None, 1);
    }

    let mut folders: Vec<String> = Vec::new();
    for f in folder_args {
        let clean = f.trim().trim_matches('/');
        if !is_safe_rel_folder(clean) {
            fail(&format!("Invalid folder name: {f}"), None, 1);
        }
        let src = home_dir.join(clean);
        if !src.is_dir() {
            fail(&format!("Selected folder does not exist: {}", src.display()), None, 1);
        }
        if !folders.iter().any(|x| x == clean) {
            folders.push(clean.to_string());
        }
    }

    if folders.is_empty() {
        fail("No valid /home folders selected", None, 1);
    }

    if let Err(e) = fs::create_dir_all(&store_dir) {
        fail(&format!("Cannot create store directory {}: {e}", store_dir.display()), None, 1);
    }

    if let Some(free) = free_space_bytes(&store_dir)
        && free < 32 * 1024 * 1024
    {
        fail(
            &format!("Low disk space in {} ({} MB free)", store_dir.display(), free / (1024 * 1024)),
            None,
            1,
        );
    }

    let t_now = local_time_now();
    let stamp = format!(
        "{:04}-{:02}-{:02}_{:02}-{:02}-{:02}",
        t_now.year, t_now.month, t_now.day, t_now.hour, t_now.minute, t_now.second
    );
    let mut out_name = format!("paithosh-data-{stamp}.pak");
    let mut out_path = store_dir.join(&out_name);
    if out_path.exists() {
        let pid = unsafe { libc::getpid() };
        out_name = format!("paithosh-data-{stamp}-{pid}.pak");
        out_path = store_dir.join(&out_name);
    }
    let tmp_path = PathBuf::from(format!("{}.tmp", out_path.display()));
    let real_tmp = fs::canonicalize(&tmp_path).unwrap_or_else(|_| tmp_path.clone());
    let real_out = fs::canonicalize(&out_path).unwrap_or_else(|_| out_path.clone());
    let real_store = fs::canonicalize(&store_dir).unwrap_or_else(|_| store_dir.clone());

    let mut total_files_est: u64 = 0;
    for folder in &folders {
        let mut stack = vec![home_dir.join(folder)];
        while let Some(cur) = stack.pop() {
            let Ok(entries) = fs::read_dir(&cur) else { continue };
            for entry in entries.flatten() {
                let Ok(ft) = entry.file_type() else { continue };
                let name = entry.file_name().to_string_lossy().into_owned();
                if ft.is_dir() && !ft.is_symlink() {
                    if exclude_cache && EXCLUDE_DIRS.contains(&name.as_str()) {
                        continue;
                    }
                    stack.push(entry.path());
                } else {
                    total_files_est += 1;
                }
            }
        }
    }
    total_files_est = total_files_est.max(1);

    let mut last_pct: i64 = -1;
    let mut emit_progress = |pct: i64| {
        if pct > last_pct {
            last_pct = pct;
            println!("PROGRESS|{pct}");
            let _ = io::stdout().flush();
        }
    };
    emit_progress(0);

    let mut file_count: u64 = 0;
    let mut uncompressed_bytes: u64 = 0;
    let mut skipped: Vec<String> = Vec::new();

    let res: Result<(String, u64), String> = (|| {
        let mut writer = PakZipWriter::create(&tmp_path).map_err(|e| e.to_string())?;

        for folder in &folders {
            let mut stack = vec![home_dir.join(folder)];
            while let Some(cur_root) = stack.pop() {
                let entries = match fs::read_dir(&cur_root) {
                    Ok(rd) => rd.flatten().collect::<Vec<_>>(),
                    Err(_) => continue,
                };
                let mut dirs: Vec<PathBuf> = Vec::new();
                let mut files: Vec<PathBuf> = Vec::new();
                for entry in entries {
                    let Ok(ft) = entry.file_type() else { continue };
                    if ft.is_dir() {
                        dirs.push(entry.path());
                    } else {
                        files.push(entry.path());
                    }
                }

                let mut next_dirs: Vec<PathBuf> = Vec::new();
                for dp in dirs {
                    let dname = dp.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
                    if exclude_cache && EXCLUDE_DIRS.contains(&dname.as_str()) {
                        continue;
                    }
                    let real_dp = fs::canonicalize(&dp).unwrap_or_else(|_| dp.clone());
                    if real_dp == real_store {
                        let rel_d = dp.strip_prefix(&home_dir).unwrap_or(&dp).to_string_lossy().into_owned();
                        skipped.push(format!("{rel_d} (backup store directory)"));
                        continue;
                    }
                    let is_sym = fs::symlink_metadata(&dp).map(|m| m.file_type().is_symlink()).unwrap_or(false);
                    if is_sym {
                        let rel_d = dp.strip_prefix(&home_dir).unwrap_or(&dp).to_string_lossy().replace('\\', "/");
                        match fs::read_link(&dp) {
                            Ok(target) => {
                                let t_str = target.to_string_lossy();
                                let (dt, dd) = dos_datetime_from_mtime(unix_now_secs());
                                writer
                                    .write_entry_bytes(&rel_d, t_str.as_bytes(), true, (S_IFLNK | 0o777) << 16, dt, dd)
                                    .map_err(|e| e.to_string())?;
                                file_count += 1;
                            }
                            Err(e) => skipped.push(format!("{rel_d} (symlink error: {e})")),
                        }
                        continue;
                    }
                    next_dirs.push(dp);
                }

                if next_dirs.is_empty() && files.is_empty() {
                    let rel_dir = cur_root.strip_prefix(&home_dir).unwrap_or(&cur_root).to_string_lossy().replace('\\', "/");
                    if !rel_dir.is_empty() && rel_dir != "." {
                        let dir_arc = format!("{}/", rel_dir.trim_end_matches('/'));
                        let (dt, dd) = dos_datetime_from_mtime(unix_now_secs());
                        writer
                            .write_entry_bytes(&dir_arc, &[], true, ((S_IFDIR | 0o755) << 16) | 0x10, dt, dd)
                            .map_err(|e| e.to_string())?;
                    }
                }

                for nd in next_dirs.into_iter().rev() {
                    stack.push(nd);
                }

                for fp in files {
                    let rp = fs::canonicalize(&fp).unwrap_or_else(|_| fp.clone());
                    if rp == real_tmp || rp == real_out {
                        continue;
                    }
                    let rel = fp.strip_prefix(&home_dir).unwrap_or(&fp).to_string_lossy().replace('\\', "/");
                    let st = match fs::symlink_metadata(&fp) {
                        Ok(s) => s,
                        Err(e) => {
                            skipped.push(format!("{rel} (stat failed: {e})"));
                            continue;
                        }
                    };
                    let mode = st.mode();
                    let fmt = mode & S_IFMT;
                    let (dt, dd) = dos_datetime_from_mtime(st.mtime());

                    if fmt == S_IFLNK {
                        match fs::read_link(&fp) {
                            Ok(target) => {
                                let t_str = target.to_string_lossy();
                                writer
                                    .write_entry_bytes(&rel, t_str.as_bytes(), true, (S_IFLNK | 0o777) << 16, dt, dd)
                                    .map_err(|e| e.to_string())?;
                                file_count += 1;
                            }
                            Err(e) => skipped.push(format!("{rel} (symlink error: {e})")),
                        }
                        continue;
                    }
                    if fmt == 0o140000 {
                        skipped.push(format!("{rel} (socket)"));
                        continue;
                    }
                    if fmt == 0o010000 {
                        skipped.push(format!("{rel} (fifo)"));
                        continue;
                    }
                    if fmt == 0o060000 || fmt == 0o020000 {
                        skipped.push(format!("{rel} (device)"));
                        continue;
                    }
                    if fmt != S_IFREG {
                        skipped.push(format!("{rel} (special file)"));
                        continue;
                    }

                    let ext_attr = (S_IFREG | (mode & 0o777)) << 16;
                    match writer.write_entry_file(&fp, &rel, ext_attr, dt, dd) {
                        Ok(sz) => {
                            file_count += 1;
                            uncompressed_bytes += sz;
                            let pct = ((file_count * 94) / total_files_est).min(94) as i64;
                            emit_progress(pct);
                        }
                        Err(e) => skipped.push(format!("{rel} (unreadable: {e})")),
                    }
                }
            }
        }

        emit_progress(95);
        let hostname = {
            let mut buf = [0i8; 256];
            if unsafe { libc::gethostname(buf.as_mut_ptr(), buf.len()) } == 0 {
                unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) }
                    .to_string_lossy()
                    .into_owned()
            } else {
                String::new()
            }
        };
        let tn = local_time_now();
        let created_at = format!(
            "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}{}",
            tn.year,
            tn.month,
            tn.day,
            tn.hour,
            tn.minute,
            tn.second,
            format_iso_offset(tn.gmtoff_secs)
        );
        let skipped_sample: Vec<String> = skipped.iter().take(25).cloned().collect();
        let manifest = json!({
            "format": "paithosh-pak",
            "version": 1,
            "created_at": created_at,
            "hostname": hostname,
            "home_dir": home_dir.to_string_lossy(),
            "folders": folders,
            "exclude_heavy_cache": exclude_cache,
            "file_count": file_count,
            "total_uncompressed_bytes": uncompressed_bytes,
            "skipped_count": skipped.len(),
            "skipped_sample": skipped_sample,
        });
        let manifest_bytes = serde_json::to_string_pretty(&manifest).unwrap();
        let (dt, dd) = dos_datetime_from_mtime(unix_now_secs());
        writer
            .write_entry_bytes(MANIFEST_NAME, manifest_bytes.as_bytes(), true, (S_IFREG | 0o644) << 16, dt, dd)
            .map_err(|e| e.to_string())?;
        writer.finish().map_err(|e| e.to_string())?;

        emit_progress(96);
        let mut verify = PakZipReader::open(&tmp_path)?;
        if let Some(bad) = verify.test_crc() {
            return Err(format!("CRC check failed after compression at {bad}"));
        }

        emit_progress(98);
        let digest = sha256_file(&tmp_path).map_err(|e| e.to_string())?;
        let size_bytes = fs::metadata(&tmp_path).map_err(|e| e.to_string())?.len();
        fs::rename(&tmp_path, &out_path).map_err(|e| e.to_string())?;
        emit_progress(100);
        Ok((digest, size_bytes))
    })();

    match res {
        Ok((digest, size_bytes)) => {
            let skipped_sample: Vec<String> = skipped.iter().take(25).cloned().collect();
            emit(
                &json!({
                    "ok": true,
                    "path": out_path.to_string_lossy(),
                    "name": out_name,
                    "sizeBytes": size_bytes,
                    "sha256": digest,
                    "fileCount": file_count,
                    "uncompressedBytes": uncompressed_bytes,
                    "folders": folders,
                    "skippedCount": skipped.len(),
                    "skippedSample": skipped_sample,
                    "crcOk": true,
                }),
                0,
            );
        }
        Err(e) => {
            let _ = fs::remove_file(&tmp_path);
            fail(&format!("Failed to create .pak archive: {e}"), None, 1);
        }
    }
}

fn cmd_list(store_dir_arg: &str) {
    let store_dir = abs_path(store_dir_arg);
    if !store_dir.is_dir() {
        emit(&json!({"ok": true, "storeDir": store_dir.to_string_lossy(), "items": []}), 0);
    }

    let rd = match fs::read_dir(&store_dir) {
        Ok(r) => r,
        Err(e) => fail(&format!("Cannot scan store directory {}: {e}", store_dir.display()), None, 1),
    };

    let mut entries: Vec<(f64, u64, String, PathBuf, bool)> = Vec::new();
    for entry in rd.flatten() {
        let p = entry.path();
        if !p.is_file() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().into_owned();
        let low = name.to_lowercase();
        if !(low.ends_with(".pak") || low.ends_with(".zip")) {
            continue;
        }
        let Ok(st) = fs::metadata(&p) else { continue };
        let mtime = (st.mtime() as f64) + (st.mtime_nsec() as f64) * 1e-9;
        entries.push((mtime, st.len(), name, p, low.ends_with(".zip")));
    }

    entries.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));

    let mut items: Vec<Value> = Vec::with_capacity(entries.len());
    for (mtime, size_bytes, name, path, legacy_zip) in entries {
        let secs = mtime.floor() as i64;
        let dt_str = local_time_from_unix(secs)
            .map(|d| format!("{:04}-{:02}-{:02} {:02}:{:02}", d.year, d.month, d.day, d.hour, d.minute))
            .unwrap_or_default();

        let mut has_manifest = false;
        let mut corrupt = false;
        let mut folders: Vec<String> = Vec::new();
        let mut file_count: u64 = 0;
        let mut uncomp: u64 = 0;
        let mut skipped_count: u64 = 0;

        match PakZipReader::open(&path) {
            Ok(mut reader) => {
                let (hm, manifest, flds, fc, _comp, unc) = summarize_archive(&mut reader);
                has_manifest = hm;
                folders = flds;
                file_count = fc;
                uncomp = unc;
                if let Some(m) = manifest {
                    skipped_count = m.get("skipped_count").and_then(|v| v.as_u64()).unwrap_or(0);
                    if let Some(mfc) = m.get("file_count").and_then(|v| v.as_u64())
                        && mfc > 0
                    {
                        file_count = mfc;
                    }
                    if let Some(munc) = m.get("total_uncompressed_bytes").and_then(|v| v.as_u64())
                        && munc > 0
                    {
                        uncomp = munc;
                    }
                }
            }
            Err(_) => corrupt = true,
        }

        items.push(json!({
            "id": name,
            "name": name,
            "path": path.to_string_lossy(),
            "sizeBytes": size_bytes,
            "mtime": mtime,
            "dateText": dt_str,
            "legacyZip": legacy_zip,
            "hasManifest": has_manifest,
            "corrupt": corrupt,
            "folders": folders,
            "fileCount": file_count,
            "uncompressedBytes": uncomp,
            "skippedCount": skipped_count,
        }));
    }

    emit(
        &json!({
            "ok": true,
            "storeDir": store_dir.to_string_lossy(),
            "items": items,
        }),
        0,
    );
}

fn cmd_import(file_arg: &str, store_dir_arg: &str, allow_zip: bool) {
    let src = abs_path(file_arg);
    let store_dir = abs_path(store_dir_arg);
    if !src.to_string_lossy().to_lowercase().ends_with(".pak") && !allow_zip {
        fail("Only .pak backup packages can be imported into the .pak store", None, 1);
    }

    let res = validate_pak(file_arg, true, true);
    if res["ok"] != Value::Bool(true) {
        emit(&res, 1);
    }

    if let Err(e) = fs::create_dir_all(&store_dir) {
        fail(&format!("Cannot create store directory: {e}"), None, 1);
    }

    let mut base = src
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    if base.to_lowercase().ends_with(".zip") {
        base = format!("{}.pak", &base[..base.len() - 4]);
    }
    let mut dst = store_dir.join(&base);

    if dst.exists()
        && let (Ok(rdst), Ok(rsrc)) = (fs::canonicalize(&dst), fs::canonicalize(&src))
        && rdst == rsrc
    {
        emit(
            &json!({
                "ok": true,
                "alreadyInStore": true,
                "path": dst.to_string_lossy(),
                "name": base,
                "sha256": res["sha256"],
                "sizeBytes": res["sizeBytes"],
            }),
            0,
        );
    }

    if dst.exists() {
        let stem = if base.to_lowercase().ends_with(".pak") {
            &base[..base.len() - 4]
        } else {
            &base
        };
        let tn = local_time_now();
        let suffix = format!("{:02}{:02}{:02}", tn.hour, tn.minute, tn.second);
        let mut cand = store_dir.join(format!("{stem}-{suffix}.pak"));
        let mut idx = 2u64;
        while cand.exists() {
            cand = store_dir.join(format!("{stem}-{suffix}-{idx}.pak"));
            idx += 1;
        }
        dst = cand;
    }

    let tmp_dst = PathBuf::from(format!("{}.tmp", dst.display()));
    if let Err(e) = fs::copy(&src, &tmp_dst).and_then(|_| fs::rename(&tmp_dst, &dst)) {
        let _ = fs::remove_file(&tmp_dst);
        fail(&format!("Failed to import .pak into store: {e}"), None, 1);
    }
    let final_size = fs::metadata(&dst).map(|m| m.len()).unwrap_or(0);
    emit(
        &json!({
            "ok": true,
            "alreadyInStore": false,
            "path": dst.to_string_lossy(),
            "name": dst.file_name().unwrap().to_string_lossy(),
            "sha256": res["sha256"],
            "sizeBytes": final_size,
        }),
        0,
    );
}

fn ensure_safe_extract_path(target_root_real: &Path, rel_name: &str) -> Result<PathBuf, String> {
    let norm = rel_name.replace('\\', "/");
    let stripped = norm.trim_start_matches('/');
    let parts: Vec<&str> = stripped.split('/').filter(|p| !p.is_empty() && *p != ".").collect();
    if parts.is_empty() || parts.contains(&"..") {
        return Err(format!("Unsafe archive entry path: {rel_name}"));
    }
    let mut cur = target_root_real.to_path_buf();
    for part in &parts[..parts.len() - 1] {
        cur.push(part);
        if fs::symlink_metadata(&cur).map(|m| m.file_type().is_symlink()).unwrap_or(false) {
            return Err(format!("Refusing to traverse symlink component during restore: {}", cur.display()));
        }
    }
    let final_path = cur.join(parts[parts.len() - 1]);
    let parent_real = fs::canonicalize(final_path.parent().unwrap_or(target_root_real))
        .unwrap_or_else(|_| normalize_path(final_path.parent().unwrap_or(target_root_real)));
    if parent_real != target_root_real && !parent_real.starts_with(target_root_real) {
        return Err(format!("Path escape detected: {}", final_path.display()));
    }
    Ok(final_path)
}

fn validate_reader(reader: &mut PakZipReader, run_crc: bool) -> (Vec<String>, Vec<String>, String) {
    let mut unsafe_paths: Vec<String> = Vec::new();
    let snapshot = reader.entries.clone();
    for info in &snapshot {
        if let Err(reason) = check_zip_entry_safety(info, reader) {
            unsafe_paths.push(reason);
        }
    }
    let (_, _, folders, _, _, _) = summarize_archive(reader);
    let bad_member = if run_crc {
        reader.test_crc().unwrap_or_default()
    } else {
        String::new()
    };
    (unsafe_paths, folders, bad_member)
}

fn restore_from_reader(reader: &mut PakZipReader, target_root: &Path) -> Result<(u64, Vec<String>), String> {
    let (unsafe_paths, folders, bad_member) = validate_reader(reader, true);
    if !unsafe_paths.is_empty() {
        return Err(format!("Blocked unsafe archive path(s): {}", unsafe_paths[0]));
    }
    if !bad_member.is_empty() {
        return Err(format!("CRC-32 verification failed at entry: {bad_member}"));
    }

    let target_root_real = fs::canonicalize(target_root).unwrap_or_else(|_| target_root.to_path_buf());
    let mut restored_count: u64 = 0;
    let snapshot = reader.entries.clone();
    for info in &snapshot {
        if info.filename == MANIFEST_NAME {
            continue;
        }
        let is_dir_entry = info.filename.ends_with('/') && info.uncomp_size == 0;
        let clean_rel = info.filename.trim_end_matches('/');
        if clean_rel.is_empty() {
            continue;
        }
        let out_path = ensure_safe_extract_path(&target_root_real, clean_rel)?;

        if info.is_symlink() {
            let raw = reader.read_entry_bytes(info)?;
            let link_target = String::from_utf8_lossy(&raw).trim_matches('\0').to_string();
            validate_symlink_target_within_root(&info.filename, &link_target)?;
            let out_path = ensure_safe_extract_path(&target_root_real, clean_rel)?;
            if let Some(par) = out_path.parent() {
                fs::create_dir_all(par).map_err(|e| e.to_string())?;
                let par_real = fs::canonicalize(par).map_err(|e| e.to_string())?;
                if par_real != target_root_real && !par_real.starts_with(&target_root_real) {
                    return Err(format!("Symlink parent escapes root: {}", par.display()));
                }
            }
            if let Ok(meta) = fs::symlink_metadata(&out_path) {
                if meta.is_dir() && !meta.file_type().is_symlink() {
                    fs::remove_dir_all(&out_path).map_err(|e| e.to_string())?;
                } else {
                    fs::remove_file(&out_path).map_err(|e| e.to_string())?;
                }
            }
            symlink(&link_target, &out_path).map_err(|e| e.to_string())?;
            restored_count += 1;
        } else if is_dir_entry || info.is_dir() {
            fs::create_dir_all(&out_path).map_err(|e| e.to_string())?;
        } else {
            if let Some(par) = out_path.parent() {
                fs::create_dir_all(par).map_err(|e| e.to_string())?;
            }
            if fs::symlink_metadata(&out_path).map(|m| m.file_type().is_symlink()).unwrap_or(false) {
                let _ = fs::remove_file(&out_path);
            }
            let f = File::create(&out_path).map_err(|e| e.to_string())?;
            let mut bw = BufWriter::new(f);
            reader.stream_entry_to(info, &mut bw)?;
            bw.flush().map_err(|e| e.to_string())?;
            let perm_bits = (info.external_attr >> 16) & 0o0777;
            if perm_bits != 0 {
                let _ = fs::set_permissions(&out_path, fs::Permissions::from_mode(perm_bits));
            }
            restored_count += 1;
        }
    }
    Ok((restored_count, folders))
}

fn cmd_restore(file_arg: &str, dest_arg: &str, mode: &str, home_arg: &str) {
    let pak_path = abs_path(file_arg);
    let home_dir = abs_path(home_arg);

    if !pak_path.is_file() {
        fail(&format!("File not found: {}", pak_path.display()), None, 1);
    }

    // Open ONCE and validate + extract from this single reader (no TOCTOU).
    let mut reader = match PakZipReader::open(&pak_path) {
        Ok(r) => r,
        Err(_) => fail("Not a valid ZIP-based .pak archive", None, 1),
    };
    let (unsafe_paths, _, bad_member) = validate_reader(&mut reader, true);
    if !unsafe_paths.is_empty() {
        fail(&format!("Blocked unsafe archive path(s): {}", unsafe_paths[0]), None, 1);
    }
    if !bad_member.is_empty() {
        fail(&format!("CRC-32 verification failed at entry: {bad_member}"), None, 1);
    }

    let base_name = pak_path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let low = base_name.to_lowercase();
    let stem_raw = if low.ends_with(".pak") || low.ends_with(".zip") {
        &base_name[..base_name.len() - 4]
    } else {
        &base_name
    };
    let stem = if stem_raw.is_empty() { "restored" } else { stem_raw };

    let target_root = if mode == "staged" {
        let base_dest = if !dest_arg.is_empty() {
            abs_path(dest_arg)
        } else {
            home_dir.join("Backups").join("restored")
        };
        if let Err(e) = fs::create_dir_all(&base_dest) {
            fail(&format!("Restore failed: {e}"), None, 1);
        }
        let mut tr = base_dest.join(stem);
        if fs::symlink_metadata(&tr).is_ok() {
            let has_contents = if tr.is_dir() {
                fs::read_dir(&tr).map(|mut r| r.next().is_some()).unwrap_or(true)
            } else {
                true
            };
            if has_contents {
                let stamp = format_timestamp_compact();
                let mut cand = base_dest.join(format!("{stem}-{stamp}"));
                let mut idx = 2u64;
                while fs::symlink_metadata(&cand).is_ok() {
                    cand = base_dest.join(format!("{stem}-{stamp}-{idx}"));
                    idx += 1;
                }
                tr = cand;
            }
        }
        if let Err(e) = fs::create_dir_all(&tr) {
            fail(&format!("Restore failed: {e}"), None, 1);
        }
        tr
    } else {
        let tr = if !dest_arg.is_empty() {
            abs_path(dest_arg)
        } else {
            home_dir
        };
        if let Err(e) = fs::create_dir_all(&tr) {
            fail(&format!("Restore failed: {e}"), None, 1);
        }
        tr
    };

    match restore_from_reader(&mut reader, &target_root) {
        Ok((restored_count, folders)) => {
            emit(
                &json!({
                    "ok": true,
                    "destDir": target_root.to_string_lossy(),
                    "mode": mode,
                    "restoredCount": restored_count,
                    "folders": folders,
                }),
                0,
            );
        }
        Err(e) => {
            fail(
                &format!("Restore failed: {e}"),
                Some(&[("destDir", Value::String(target_root.to_string_lossy().into_owned()))]),
                1,
            );
        }
    }
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        return 2;
    }
    match args[0].as_str() {
        "create" => {
            let mut home = None;
            let mut store_dir = None;
            let mut exclude_cache = "1".to_string();
            let mut folders: Vec<String> = Vec::new();
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--home" if i + 1 < args.len() => {
                        home = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--store-dir" if i + 1 < args.len() => {
                        store_dir = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--exclude-cache" if i + 1 < args.len() => {
                        exclude_cache = args[i + 1].clone();
                        i += 2;
                    }
                    "--folders" => {
                        i += 1;
                        while i < args.len() && !args[i].starts_with("--") {
                            folders.push(args[i].clone());
                            i += 1;
                        }
                    }
                    _ => return 2,
                }
            }
            let (Some(h), Some(sd)) = (home, store_dir) else {
                return 2;
            };
            cmd_create(&h, &sd, exclude_cache == "1", &folders);
            0
        }
        "list" => {
            let mut store_dir = None;
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--store-dir" if i + 1 < args.len() => {
                        store_dir = Some(args[i + 1].clone());
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            let Some(sd) = store_dir else { return 2 };
            cmd_list(&sd);
            0
        }
        "inspect" | "verify" => {
            let mut file = None;
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--file" if i + 1 < args.len() => {
                        file = Some(args[i + 1].clone());
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            let Some(f) = file else { return 2 };
            let is_verify = args[0] == "verify";
            let res = validate_pak(&f, is_verify, is_verify);
            let code = if res["ok"] == Value::Bool(true) { 0 } else { 1 };
            emit(&res, code);
        }
        "import" => {
            let mut file = None;
            let mut store_dir = None;
            let mut allow_zip = false;
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--file" if i + 1 < args.len() => {
                        file = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--store-dir" if i + 1 < args.len() => {
                        store_dir = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--allow-zip" => {
                        allow_zip = true;
                        i += 1;
                    }
                    _ => return 2,
                }
            }
            let (Some(f), Some(sd)) = (file, store_dir) else {
                return 2;
            };
            cmd_import(&f, &sd, allow_zip);
            0
        }
        "restore" => {
            let mut file = None;
            let mut dest = String::new();
            let mut mode = "staged".to_string();
            let mut home = None;
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--file" if i + 1 < args.len() => {
                        file = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--dest" if i + 1 < args.len() => {
                        dest = args[i + 1].clone();
                        i += 2;
                    }
                    "--mode" if i + 1 < args.len() => {
                        mode = args[i + 1].clone();
                        i += 2;
                    }
                    "--home" if i + 1 < args.len() => {
                        home = Some(args[i + 1].clone());
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            let (Some(f), Some(h)) = (file, home) else {
                return 2;
            };
            if mode != "staged" && mode != "direct" {
                return 2;
            }
            cmd_restore(&f, &dest, &mode, &h);
            0
        }
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_tmp(label: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = env::temp_dir().join(format!("paithosh-pak-{label}-{}-{nanos}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn roundtrip_pack_validate_restore_and_cdh_flags() {
        let tmp = test_tmp("roundtrip");
        let src_file = tmp.join("hello.txt");
        fs::write(&src_file, b"hello pak world").unwrap();
        let pak_path = tmp.join("test.pak");

        let mut writer = PakZipWriter::create(&pak_path).unwrap();
        writer
            .write_entry_file(&src_file, "cfg/hello.txt", (S_IFREG | 0o644) << 16, 0, (1 << 5) | 1)
            .unwrap();
        let link_target = b"hello.txt";
        let mut h = CrcHasher::new();
        h.update(link_target);
        writer
            .write_raw_payload(
                "cfg/hello-link",
                link_target,
                0,
                h.finalize(),
                link_target.len() as u64,
                link_target.len() as u64,
                (S_IFLNK | 0o777) << 16,
                0,
                (1 << 5) | 1,
            )
            .unwrap();
        writer.finish().unwrap();

        let mut reader = PakZipReader::open(&pak_path).unwrap();
        let e_file = reader.entries.iter().find(|e| e.filename == "cfg/hello.txt").unwrap();
        assert!(e_file.has_data_descriptor);
        let e_link = reader.entries.iter().find(|e| e.filename == "cfg/hello-link").unwrap();
        assert!(!e_link.has_data_descriptor);

        let dest = tmp.join("restored");
        fs::create_dir_all(&dest).unwrap();
        let (count, folders) = restore_from_reader(&mut reader, &dest).unwrap();
        assert_eq!(count, 2);
        assert_eq!(folders, vec!["cfg".to_string()]);
        assert_eq!(fs::read(dest.join("cfg/hello.txt")).unwrap(), b"hello pak world");
        assert_eq!(fs::read_link(dest.join("cfg/hello-link")).unwrap(), PathBuf::from("hello.txt"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn zip_bomb_exceeding_declared_size_is_rejected() {
        let tmp = test_tmp("zipbomb");
        let pak_path = tmp.join("bomb.pak");
        let payload = vec![b'A'; 65536];
        let mut enc = DeflateEncoder::new(Vec::new(), Compression::best());
        enc.write_all(&payload).unwrap();
        let comp = enc.finish().unwrap();
        let mut h = CrcHasher::new();
        h.update(&payload);

        let mut writer = PakZipWriter::create(&pak_path).unwrap();
        // Lie about uncomp_size: claim only 16 bytes when deflate expands to 65536 bytes.
        writer
            .write_raw_payload(
                "bomb.txt",
                &comp,
                8,
                h.finalize(),
                comp.len() as u64,
                16,
                (S_IFREG | 0o644) << 16,
                0,
                (1 << 5) | 1,
            )
            .unwrap();
        writer.finish().unwrap();

        let mut reader = PakZipReader::open(&pak_path).unwrap();
        let entry = reader.entries[0].clone();
        let err = reader.stream_entry_to(&entry, &mut io::sink()).unwrap_err();
        assert!(err.contains("exceeds declared limit"), "unexpected err: {err}");

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn path_traversal_and_symlink_escape_are_rejected() {
        let tmp = test_tmp("escape");
        let pak_path = tmp.join("escape.pak");
        let mut writer = PakZipWriter::create(&pak_path).unwrap();
        let bad_entries = [
            ("../evil.txt", b"x".as_slice(), S_IFREG | 0o644),
            ("/etc/passwd", b"x".as_slice(), S_IFREG | 0o644),
            ("cfg/escape", b"../../etc/passwd".as_slice(), S_IFLNK | 0o777),
            ("cfg/abslink", b"/etc/shadow".as_slice(), S_IFLNK | 0o777),
        ];
        for (name, data, mode) in bad_entries {
            let mut h = CrcHasher::new();
            h.update(data);
            writer
                .write_raw_payload(
                    name,
                    data,
                    0,
                    h.finalize(),
                    data.len() as u64,
                    data.len() as u64,
                    mode << 16,
                    0,
                    (1 << 5) | 1,
                )
                .unwrap();
        }
        writer.finish().unwrap();

        let mut reader = PakZipReader::open(&pak_path).unwrap();
        let (unsafe_paths, _, _) = validate_reader(&mut reader, false);
        assert_eq!(unsafe_paths.len(), 4);

        let dest = tmp.join("out");
        fs::create_dir_all(&dest).unwrap();
        assert!(restore_from_reader(&mut reader, &dest).is_err());

        let _ = fs::remove_dir_all(&tmp);
    }
}
