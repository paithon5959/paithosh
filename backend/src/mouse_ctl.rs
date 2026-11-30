use std::env;
use std::ffi::CString;
use std::mem::{size_of, zeroed};
use std::slice;
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const UI_SET_EVBIT: libc::Ioctl = 0x4004_5564;
const UI_SET_KEYBIT: libc::Ioctl = 0x4004_5565;
const UI_SET_ABSBIT: libc::Ioctl = 0x4004_5567;
const UI_DEV_CREATE: libc::Ioctl = 0x5501;
const UI_DEV_DESTROY: libc::Ioctl = 0x5502;

const EV_SYN: u16 = 0x00;
const EV_KEY: u16 = 0x01;
const EV_ABS: u16 = 0x03;
const SYN_REPORT: u16 = 0x00;

const BTN_LEFT: i32 = 0x110;
const BTN_RIGHT: i32 = 0x111;
const ABS_X: usize = 0x00;
const ABS_Y: usize = 0x01;
const BUS_USB: u16 = 0x03;

#[repr(C)]
struct UInputUserDev {
    name: [u8; 80],
    id_bustype: u16,
    id_vendor: u16,
    id_product: u16,
    id_version: u16,
    ff_effects_max: u32,
    absmax: [i32; 64],
    absmin: [i32; 64],
    absfuzz: [i32; 64],
    absflat: [i32; 64],
}

#[repr(C)]
struct InputEvent {
    tv_sec: libc::c_long,
    tv_usec: libc::c_long,
    type_: u16,
    code: u16,
    value: i32,
}

fn write_all_raw<T>(fd: libc::c_int, data: &T) -> bool {
    let bytes = unsafe { slice::from_raw_parts((data as *const T).cast::<u8>(), size_of::<T>()) };
    let mut off = 0;
    while off < bytes.len() {
        let rc = unsafe {
            libc::write(
                fd,
                bytes[off..].as_ptr().cast::<libc::c_void>(),
                bytes.len() - off,
            )
        };
        if rc <= 0 {
            return false;
        }
        off += rc as usize;
    }
    true
}

fn emit(fd: libc::c_int, etype: u16, code: u16, val: i32) {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    let ev = InputEvent {
        tv_sec: now.as_secs() as libc::c_long,
        tv_usec: now.subsec_micros() as libc::c_long,
        type_: etype,
        code,
        value: val,
    };
    let _ = write_all_raw(fd, &ev);
}

fn parse_coords(args: &[String]) -> Result<(&str, i32, i32, i32, i32), String> {
    if args.len() < 3 {
        return Err(
            "Usage: mouse-ctl <move|click|rightclick> <x> <y> [screen_w screen_h]".to_string(),
        );
    }
    let action = args[0].as_str();
    let x_f: f64 = args[1]
        .parse()
        .map_err(|_| format!("invalid x '{}'", args[1]))?;
    let y_f: f64 = args[2]
        .parse()
        .map_err(|_| format!("invalid y '{}'", args[2]))?;
    let sw: i32 = if args.len() > 3 {
        args[3]
            .parse()
            .map_err(|_| format!("invalid screen_w '{}'", args[3]))?
    } else {
        1920
    };
    let sh: i32 = if args.len() > 4 {
        args[4]
            .parse()
            .map_err(|_| format!("invalid screen_h '{}'", args[4]))?
    } else {
        1080
    };
    Ok((action, x_f as i32, y_f as i32, sw, sh))
}

pub fn run(args: &[String]) -> i32 {
    let (action, x, y, sw, sh) = match parse_coords(args) {
        Ok(v) => v,
        Err(msg) => {
            println!("{msg}");
            return 1;
        }
    };

    let dev_path = env::var("PAITHOSH_UINPUT_DEV").unwrap_or_else(|_| "/dev/uinput".to_string());
    let Ok(c_path) = CString::new(dev_path.as_str()) else {
        eprintln!("paithosh mouse-ctl: invalid device path");
        return 1;
    };

    let fd = unsafe { libc::open(c_path.as_ptr(), libc::O_WRONLY | libc::O_NONBLOCK) };
    if fd < 0 {
        eprintln!(
            "paithosh mouse-ctl: failed to open {dev_path}: {}",
            std::io::Error::last_os_error()
        );
        return 1;
    }

    let mut exit_code = 0;
    unsafe {
        let mut ok = libc::ioctl(fd, UI_SET_EVBIT, EV_KEY as libc::c_int) >= 0;
        ok &= libc::ioctl(fd, UI_SET_KEYBIT, BTN_LEFT) >= 0;
        ok &= libc::ioctl(fd, UI_SET_KEYBIT, BTN_RIGHT) >= 0;
        ok &= libc::ioctl(fd, UI_SET_EVBIT, EV_ABS as libc::c_int) >= 0;
        ok &= libc::ioctl(fd, UI_SET_ABSBIT, ABS_X as libc::c_int) >= 0;
        ok &= libc::ioctl(fd, UI_SET_ABSBIT, ABS_Y as libc::c_int) >= 0;

        if !ok {
            eprintln!("paithosh mouse-ctl: uinput ioctl bit setup failed");
            libc::close(fd);
            return 1;
        }

        let mut udev: UInputUserDev = zeroed();
        let name = b"paithosh-virtual-mouse";
        udev.name[..name.len()].copy_from_slice(name);
        udev.id_bustype = BUS_USB;
        udev.id_vendor = 0x1234;
        udev.id_product = 0x5678;
        udev.id_version = 1;
        udev.absmin[ABS_X] = 0;
        udev.absmax[ABS_X] = sw;
        udev.absmin[ABS_Y] = 0;
        udev.absmax[ABS_Y] = sh;

        if !write_all_raw(fd, &udev) || libc::ioctl(fd, UI_DEV_CREATE) < 0 {
            eprintln!("paithosh mouse-ctl: failed to create uinput device");
            exit_code = 1;
        } else {
            thread::sleep(Duration::from_millis(250));

            emit(fd, EV_ABS, ABS_X as u16, x);
            emit(fd, EV_ABS, ABS_Y as u16, y);
            emit(fd, EV_SYN, SYN_REPORT, 0);
            thread::sleep(Duration::from_millis(80));

            if action == "click" {
                emit(fd, EV_KEY, BTN_LEFT as u16, 1);
                emit(fd, EV_SYN, SYN_REPORT, 0);
                thread::sleep(Duration::from_millis(50));
                emit(fd, EV_KEY, BTN_LEFT as u16, 0);
                emit(fd, EV_SYN, SYN_REPORT, 0);
            } else if action == "rightclick" {
                emit(fd, EV_KEY, BTN_RIGHT as u16, 1);
                emit(fd, EV_SYN, SYN_REPORT, 0);
                thread::sleep(Duration::from_millis(50));
                emit(fd, EV_KEY, BTN_RIGHT as u16, 0);
                emit(fd, EV_SYN, SYN_REPORT, 0);
            }

            thread::sleep(Duration::from_millis(150));
            let _ = libc::ioctl(fd, UI_DEV_DESTROY);
        }

        libc::close(fd);
    }

    exit_code
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::mem::offset_of;

    #[test]
    fn uinput_structs_match_linux_abi() {
        assert_eq!(size_of::<UInputUserDev>(), 1116);
        assert_eq!(offset_of!(UInputUserDev, id_bustype), 80);
        assert_eq!(offset_of!(UInputUserDev, ff_effects_max), 88);
        assert_eq!(offset_of!(UInputUserDev, absmax), 92);
        assert_eq!(size_of::<InputEvent>(), size_of::<libc::c_long>() * 2 + 8);
    }

    #[test]
    fn parses_args_with_float_coords_and_defaults() {
        let args = vec!["click".into(), "120.7".into(), "340.2".into()];
        assert_eq!(parse_coords(&args).unwrap(), ("click", 120, 340, 1920, 1080));
        let args2 = vec![
            "rightclick".into(),
            "10".into(),
            "20".into(),
            "2560".into(),
            "1440".into(),
        ];
        assert_eq!(
            parse_coords(&args2).unwrap(),
            ("rightclick", 10, 20, 2560, 1440)
        );
        assert!(parse_coords(&["move".into()]).is_err());
    }
}
