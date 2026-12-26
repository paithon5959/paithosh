use std::env;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

pub struct DbusClient {
    stream: UnixStream,
    next_serial: u32,
}

#[derive(Debug)]
pub struct ImInfo {
    pub im_name: String,
    pub native_name: String,
    pub lang_code: String,
}

fn hex_decode_percent(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len()
            && let (Some(hi), Some(lo)) = (hex_nibble(bytes[i + 1]), hex_nibble(bytes[i + 2]))
        {
            out.push((hi << 4) | lo);
            i += 3;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn resolve_session_bus_path() -> io::Result<PathBuf> {
    if let Ok(addr) = env::var("DBUS_SESSION_BUS_ADDRESS") {
        for part in addr.split(';') {
            let part = part.trim();
            if let Some(rest) = part.strip_prefix("unix:") {
                for kv in rest.split(',') {
                    if let Some(p) = kv.strip_prefix("path=") {
                        return Ok(PathBuf::from(hex_decode_percent(p)));
                    }
                }
            }
        }
    }
    let rt = crate::util::runtime_dir();
    let fallback = rt.join("bus");
    if fallback.exists() {
        return Ok(fallback);
    }
    Err(io::Error::new(
        io::ErrorKind::NotFound,
        "No unix:path D-Bus session bus address",
    ))
}

fn align_up(v: usize, align: usize) -> usize {
    (v + align - 1) & !(align - 1)
}

fn write_align(buf: &mut Vec<u8>, align: usize) {
    let target = align_up(buf.len(), align);
    buf.resize(target, 0);
}

fn write_dbus_str(buf: &mut Vec<u8>, s: &str) {
    write_align(buf, 4);
    let b = s.as_bytes();
    buf.extend_from_slice(&(b.len() as u32).to_le_bytes());
    buf.extend_from_slice(b);
    buf.push(0);
}

fn write_dbus_sig(buf: &mut Vec<u8>, s: &str) {
    let b = s.as_bytes();
    buf.push(b.len() as u8);
    buf.extend_from_slice(b);
    buf.push(0);
}

fn push_header_str_field(fields: &mut Vec<u8>, code: u8, sig: &str, val: &str) {
    write_align(fields, 8);
    fields.push(code);
    write_dbus_sig(fields, sig);
    if sig == "g" {
        write_dbus_sig(fields, val);
    } else {
        write_dbus_str(fields, val);
    }
}

fn build_method_call(
    serial: u32,
    path: &str,
    iface: &str,
    member: &str,
    dest: &str,
    body: &[u8],
    body_sig: Option<&str>,
) -> Vec<u8> {
    let mut fields = Vec::with_capacity(96);
    push_header_str_field(&mut fields, 1, "o", path);
    push_header_str_field(&mut fields, 2, "s", iface);
    push_header_str_field(&mut fields, 3, "s", member);
    push_header_str_field(&mut fields, 6, "s", dest);
    if let Some(sig) = body_sig {
        push_header_str_field(&mut fields, 8, "g", sig);
    }

    let mut msg = Vec::with_capacity(16 + fields.len() + 8 + body.len());
    msg.push(b'l'); // little-endian
    msg.push(1);    // METHOD_CALL
    msg.push(0);    // flags
    msg.push(1);    // protocol major v1
    msg.extend_from_slice(&(body.len() as u32).to_le_bytes());
    msg.extend_from_slice(&serial.to_le_bytes());
    msg.extend_from_slice(&(fields.len() as u32).to_le_bytes());
    msg.extend_from_slice(&fields);
    write_align(&mut msg, 8);
    msg.extend_from_slice(body);
    msg
}

fn read_u32(data: &[u8], off: &mut usize, le: bool) -> io::Result<u32> {
    if *off + 4 > data.len() {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "u32"));
    }
    let arr: [u8; 4] = data[*off..*off + 4].try_into().unwrap();
    *off += 4;
    Ok(if le { u32::from_le_bytes(arr) } else { u32::from_be_bytes(arr) })
}

fn read_dbus_str(data: &[u8], off: &mut usize, le: bool) -> io::Result<String> {
    *off = align_up(*off, 4);
    let len = read_u32(data, off, le)? as usize;
    if *off + len + 1 > data.len() {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "str"));
    }
    let s = String::from_utf8_lossy(&data[*off..*off + len]).into_owned();
    *off += len + 1;
    Ok(s)
}

fn read_dbus_sig(data: &[u8], off: &mut usize) -> io::Result<String> {
    if *off >= data.len() {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "sig len"));
    }
    let len = data[*off] as usize;
    *off += 1;
    if *off + len + 1 > data.len() {
        return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "sig"));
    }
    let s = String::from_utf8_lossy(&data[*off..*off + len]).into_owned();
    *off += len + 1;
    Ok(s)
}

fn skip_variant_value(sig: &str, data: &[u8], off: &mut usize, le: bool) -> io::Result<()> {
    match sig {
        "s" | "o" => {
            let _ = read_dbus_str(data, off, le)?;
        }
        "g" => {
            let _ = read_dbus_sig(data, off)?;
        }
        "u" | "i" => {
            *off = align_up(*off, 4);
            if *off + 4 > data.len() {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "u32"));
            }
            *off += 4;
        }
        "y" => {
            if *off >= data.len() {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "byte"));
            }
            *off += 1;
        }
        "b" => {
            *off = align_up(*off, 4);
            if *off + 4 > data.len() {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "bool"));
            }
            *off += 4;
        }
        "t" | "x" | "d" => {
            *off = align_up(*off, 8);
            if *off + 8 > data.len() {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "u64"));
            }
            *off += 8;
        }
        _ => {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                format!("unsupported header variant sig: {sig}"),
            ));
        }
    }
    Ok(())
}

impl DbusClient {
    pub fn connect_session() -> io::Result<Self> {
        let sock_path = resolve_session_bus_path()?;
        let mut stream = UnixStream::connect(&sock_path)?;
        stream.set_read_timeout(Some(Duration::from_millis(1200)))?;
        stream.set_write_timeout(Some(Duration::from_millis(1200)))?;

        // SASL EXTERNAL authentication
        let uid_str = unsafe { libc::geteuid() }.to_string();
        let uid_hex: String = uid_str.bytes().map(|b| format!("{b:02x}")).collect();
        stream.write_all(format!("\0AUTH EXTERNAL {uid_hex}\r\n").as_bytes())?;
        stream.flush()?;

        let mut line = String::new();
        {
            let mut reader = BufReader::new(&stream);
            reader.read_line(&mut line)?;
        }
        if !line.starts_with("OK ") {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                format!("D-Bus auth failed: {}", line.trim()),
            ));
        }
        stream.write_all(b"BEGIN\r\n")?;
        stream.flush()?;

        let mut client = Self {
            stream,
            next_serial: 1,
        };
        client.hello()?;
        Ok(client)
    }

    fn read_message(&mut self) -> io::Result<(u8, bool, Option<u32>, Vec<u8>)> {
        let mut fixed = [0u8; 16];
        self.stream.read_exact(&mut fixed)?;
        let le = match fixed[0] {
            b'l' => true,
            b'B' => false,
            _ => return Err(io::Error::new(io::ErrorKind::InvalidData, "bad dbus endian")),
        };
        let msg_type = fixed[1];
        let body_len = if le {
            u32::from_le_bytes(fixed[4..8].try_into().unwrap())
        } else {
            u32::from_be_bytes(fixed[4..8].try_into().unwrap())
        } as usize;
        let fields_len = if le {
            u32::from_le_bytes(fixed[12..16].try_into().unwrap())
        } else {
            u32::from_be_bytes(fixed[12..16].try_into().unwrap())
        } as usize;

        if fields_len > 1_048_576 || body_len > 4_194_304 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "dbus frame too large"));
        }

        let total_header = 16 + fields_len;
        let padded_header = align_up(total_header, 8);
        let pad_len = padded_header - total_header;
        let mut rest = vec![0u8; fields_len + pad_len + body_len];
        self.stream.read_exact(&mut rest)?;

        let fields_bytes = &rest[..fields_len];
        let mut reply_serial = None;
        let mut off = 0usize;
        while off < fields_bytes.len() {
            off = align_up(off, 8);
            if off >= fields_bytes.len() {
                break;
            }
            let code = fields_bytes[off];
            off += 1;
            let vsig = read_dbus_sig(fields_bytes, &mut off)?;
            if code == 5 && vsig == "u" {
                off = align_up(off, 4);
                reply_serial = Some(read_u32(fields_bytes, &mut off, le)?);
            } else {
                skip_variant_value(&vsig, fields_bytes, &mut off, le)?;
            }
        }

        let body = rest[fields_len + pad_len..].to_vec();
        Ok((msg_type, le, reply_serial, body))
    }

    fn call(
        &mut self,
        path: &str,
        iface: &str,
        member: &str,
        dest: &str,
        body: &[u8],
        body_sig: Option<&str>,
    ) -> io::Result<(bool, Vec<u8>)> {
        let serial = self.next_serial;
        self.next_serial = self.next_serial.wrapping_add(1).max(1);
        let pkt = build_method_call(serial, path, iface, member, dest, body, body_sig);
        self.stream.write_all(&pkt)?;
        self.stream.flush()?;

        loop {
            let (msg_type, le, reply_serial, resp_body) = self.read_message()?;
            if reply_serial == Some(serial) {
                if msg_type == 2 {
                    return Ok((le, resp_body));
                }
                if msg_type == 3 {
                    let mut off = 0usize;
                    let err_txt = read_dbus_str(&resp_body, &mut off, le)
                        .unwrap_or_else(|_| "D-Bus method error".to_string());
                    return Err(io::Error::other(err_txt));
                }
            }
        }
    }

    fn hello(&mut self) -> io::Result<()> {
        let _ = self.call(
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "Hello",
            "org.freedesktop.DBus",
            &[],
            None,
        )?;
        Ok(())
    }

    pub fn fcitx_current_im(&mut self) -> io::Result<ImInfo> {
        let (le, body) = self.call(
            "/controller",
            "org.fcitx.Fcitx.Controller1",
            "CurrentInputMethodInfo",
            "org.fcitx.Fcitx5",
            &[],
            None,
        )?;
        // Signature: sssssssbsa{sv}
        let mut off = 0usize;
        let im_name = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let name = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let native_name = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let _icon = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let _label = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let lang_code = read_dbus_str(&body, &mut off, le).unwrap_or_default();
        let chosen_native = if native_name.is_empty() { name } else { native_name };
        Ok(ImInfo {
            im_name,
            native_name: chosen_native,
            lang_code,
        })
    }

    pub fn fcitx_reload_config(&mut self) -> io::Result<()> {
        let _ = self.call(
            "/controller",
            "org.fcitx.Fcitx.Controller1",
            "ReloadConfig",
            "org.fcitx.Fcitx5",
            &[],
            None,
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn percent_decode_and_alignment() {
        assert_eq!(hex_decode_percent("/run/user/1000/bus%20path%2F1"), "/run/user/1000/bus path/1");
        assert_eq!(hex_decode_percent("bad%2g%2"), "bad%2g%2");
        assert_eq!(align_up(0, 8), 0);
        assert_eq!(align_up(1, 8), 8);
        assert_eq!(align_up(8, 8), 8);
        assert_eq!(align_up(5, 4), 8);
    }

    #[test]
    fn wire_str_and_sig_roundtrip_le_and_be() {
        let mut buf = Vec::new();
        buf.push(0x42); // force 4-byte alignment padding
        write_dbus_str(&mut buf, "paithosh");
        write_dbus_sig(&mut buf, "sa{sv}");

        let mut off = 1;
        assert_eq!(read_dbus_str(&buf, &mut off, true).unwrap(), "paithosh");
        assert_eq!(read_dbus_sig(&buf, &mut off).unwrap(), "sa{sv}");
        assert_eq!(off, buf.len());

        // Big-endian length decode check
        let mut be = vec![0, 0, 0, 3, b'a', b'b', b'c', 0];
        let mut boff = 0;
        assert_eq!(read_dbus_str(&be, &mut boff, false).unwrap(), "abc");
        be.truncate(5);
        let mut eoff = 0;
        assert!(read_dbus_str(&be, &mut eoff, false).is_err());
    }

    #[test]
    fn skip_variant_value_handles_scalars_strings_and_errors() {
        let mut buf = Vec::new();
        write_dbus_str(&mut buf, "hello");
        write_dbus_sig(&mut buf, "u");
        write_align(&mut buf, 4);
        buf.extend_from_slice(&42u32.to_le_bytes());
        buf.push(0xaa); // byte
        write_align(&mut buf, 4);
        buf.extend_from_slice(&1u32.to_le_bytes()); // bool
        write_align(&mut buf, 8);
        buf.extend_from_slice(&0x0102030405060708u64.to_le_bytes());

        let mut off = 0;
        skip_variant_value("s", &buf, &mut off, true).unwrap();
        skip_variant_value("g", &buf, &mut off, true).unwrap();
        skip_variant_value("u", &buf, &mut off, true).unwrap();
        skip_variant_value("y", &buf, &mut off, true).unwrap();
        skip_variant_value("b", &buf, &mut off, true).unwrap();
        skip_variant_value("t", &buf, &mut off, true).unwrap();
        assert_eq!(off, buf.len());

        let mut bad_off = 0;
        assert!(skip_variant_value("a{sv}", &buf, &mut bad_off, true).is_err());
    }

    #[test]
    fn build_method_call_frames_valid_dbus_header() {
        let body = [1u8, 2, 3, 4];
        let pkt = build_method_call(
            7,
            "/controller",
            "org.fcitx.Fcitx.Controller1",
            "ReloadConfig",
            "org.fcitx.Fcitx5",
            &body,
            Some("u"),
        );
        assert_eq!(pkt[0], b'l');
        assert_eq!(pkt[1], 1); // METHOD_CALL
        assert_eq!(pkt[3], 1); // protocol v1
        assert_eq!(u32::from_le_bytes(pkt[4..8].try_into().unwrap()), 4);
        assert_eq!(u32::from_le_bytes(pkt[8..12].try_into().unwrap()), 7);
        let fields_len = u32::from_le_bytes(pkt[12..16].try_into().unwrap()) as usize;
        let header_end = align_up(16 + fields_len, 8);
        assert_eq!(&pkt[header_end..], &body);

        // Parse back header fields to verify framing
        let fields = &pkt[16..16 + fields_len];
        let mut off = 0;
        let mut seen_codes = Vec::new();
        while off < fields.len() {
            off = align_up(off, 8);
            let code = fields[off];
            off += 1;
            let vsig = read_dbus_sig(fields, &mut off).unwrap();
            skip_variant_value(&vsig, fields, &mut off, true).unwrap();
            seen_codes.push(code);
        }
        assert_eq!(seen_codes, vec![1, 2, 3, 6, 8]);
    }
}
