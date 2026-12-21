use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use crate::open_url::resolve_shell_dir;

const FALLBACK_FILE_MANAGERS: &[&str] = &["dolphin", "nautilus", "thunar", "nemo", "pcmanfm"];

#[derive(Debug, PartialEq, Eq)]
pub struct FileArgs {
    pub detach: bool,
    pub target: Option<String>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum ParseResult {
    Help,
    Args(FileArgs),
    Error(String),
}

#[derive(Debug, PartialEq, Eq)]
pub struct ResolvedTarget {
    pub dir: PathBuf,
    pub select: Option<PathBuf>,
}

fn print_help() {
    println!(
        "Usage: paithosh file [--detach] [PATH_OR_URI]\n\n\
         Open a directory or file inside Paithosh Files (with system file manager fallback).\n\n\
         OPTIONS:\n\
           -d, --detach    Detach Paithosh Files into a standalone window\n\
           -h, --help      Show this help\n\
           --              Stop flag parsing"
    );
}

pub fn parse_args(args: &[String]) -> ParseResult {
    let mut detach = false;
    let mut target: Option<String> = None;
    let mut end_of_flags = false;

    for arg in args {
        if !end_of_flags {
            match arg.as_str() {
                "-h" | "--help" => return ParseResult::Help,
                "-d" | "--detach" => {
                    detach = true;
                    continue;
                }
                "--" => {
                    end_of_flags = true;
                    continue;
                }
                s if s.starts_with('-') && s.len() > 1 => {
                    return ParseResult::Error(format!("unknown flag '{s}'"));
                }
                _ => {}
            }
        }
        if target.is_some() {
            return ParseResult::Error("expected at most one path or URI argument".to_string());
        }
        target = Some(arg.clone());
    }

    ParseResult::Args(FileArgs { detach, target })
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn percent_decode(input: &str) -> Result<String, String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            if i + 2 >= bytes.len() {
                return Err(format!("invalid percent-encoding in URI: {input}"));
            }
            let hi = hex_val(bytes[i + 1])
                .ok_or_else(|| format!("invalid percent-encoding in URI: {input}"))?;
            let lo = hex_val(bytes[i + 2])
                .ok_or_else(|| format!("invalid percent-encoding in URI: {input}"))?;
            out.push((hi << 4) | lo);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8(out).map_err(|_| format!("non-UTF-8 path in URI: {input}"))
}

pub fn parse_target_input(raw: &str, cwd: &Path, home: Option<&Path>) -> Result<PathBuf, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(cwd.to_path_buf());
    }

    // Handle file:// URIs (e.g. from xdg-open / external apps via %U)
    if let Some(rest) = trimmed
        .strip_prefix("file://")
        .or_else(|| trimmed.strip_prefix("FILE://"))
    {
        let without_qf = rest.split(['?', '#']).next().unwrap_or("");
        let path_part = if let Some(stripped) = without_qf.strip_prefix('/') {
            format!("/{stripped}")
        } else if let Some(stripped) = without_qf.strip_prefix("localhost/") {
            format!("/{stripped}")
        } else if without_qf.eq_ignore_ascii_case("localhost") || without_qf.is_empty() {
            "/".to_string()
        } else {
            return Err(format!("unsupported remote file:// URI: {trimmed}"));
        };
        let decoded = percent_decode(&path_part)?;
        return Ok(PathBuf::from(decoded));
    }

    // Handle leading ~ or ~/
    if trimmed == "~" {
        if let Some(h) = home {
            return Ok(h.to_path_buf());
        }
    } else if let Some(sub) = trimmed.strip_prefix("~/") {
        if let Some(h) = home {
            return Ok(h.join(sub));
        }
    }

    let p = Path::new(trimmed);
    if p.is_absolute() {
        Ok(p.to_path_buf())
    } else {
        Ok(cwd.join(p))
    }
}

pub fn resolve_target(raw_path: &Path) -> Result<ResolvedTarget, String> {
    let meta = fs::metadata(raw_path)
        .map_err(|err| format!("cannot access '{}': {err}", raw_path.display()))?;
    let canon = fs::canonicalize(raw_path)
        .map_err(|err| format!("cannot resolve '{}': {err}", raw_path.display()))?;

    if meta.is_dir() {
        Ok(ResolvedTarget {
            dir: canon,
            select: None,
        })
    } else {
        let parent = canon
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .map(Path::to_path_buf)
            .unwrap_or_else(|| PathBuf::from("/"));
        Ok(ResolvedTarget {
            dir: parent,
            select: Some(canon),
        })
    }
}

fn find_in_path(bin: &str) -> Option<PathBuf> {
    let path_var = env::var_os("PATH")?;
    for dir in env::split_paths(&path_var) {
        let candidate = dir.join(bin);
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    None
}

fn open_with_fallback_fm(dir: &Path) -> Result<(), String> {
    for fm in FALLBACK_FILE_MANAGERS {
        if let Some(bin) = find_in_path(fm) {
            return Command::new(bin)
                .arg(dir)
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
                .map(|_| ())
                .map_err(|err| format!("failed to launch fallback '{fm}': {err}"));
        }
    }
    Err("Quickshell IPC unavailable and no fallback file manager found".to_string())
}

fn invoke_qs_ipc(shell_dir: &Path, target: &ResolvedTarget, detach: bool) -> bool {
    let dir_str = target.dir.to_string_lossy();
    let sel_str = target
        .select
        .as_ref()
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or_default();

    let status = Command::new("qs")
        .arg("ipc")
        .arg("-p")
        .arg(shell_dir)
        .args(["call", "paithosh", "openFilesAt", &dir_str, &sel_str])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    let Ok(s) = status else {
        return false;
    };
    if !s.success() {
        return false;
    }

    if detach {
        let _ = Command::new("qs")
            .arg("ipc")
            .arg("-p")
            .arg(shell_dir)
            .args(["call", "paithosh", "detachApp", "files"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    true
}

pub fn run(args: &[String]) -> i32 {
    let parsed = match parse_args(args) {
        ParseResult::Help => {
            print_help();
            return 0;
        }
        ParseResult::Error(msg) => {
            eprintln!("paithosh file: {msg} (try --help)");
            return 2;
        }
        ParseResult::Args(a) => a,
    };

    let home = env::var_os("HOME").map(PathBuf::from);
    let cwd = env::current_dir()
        .or_else(|_| home.clone().ok_or(()))
        .unwrap_or_else(|_| PathBuf::from("/"));

    let raw_path = match parsed.target.as_deref() {
        Some(raw) => match parse_target_input(raw, &cwd, home.as_deref()) {
            Ok(p) => p,
            Err(err) => {
                eprintln!("paithosh file: {err}");
                return 2;
            }
        },
        None => cwd,
    };

    let target = match resolve_target(&raw_path) {
        Ok(t) => t,
        Err(err) => {
            eprintln!("paithosh file: {err}");
            return 1;
        }
    };

    let shell_dir = resolve_shell_dir();
    if invoke_qs_ipc(&shell_dir, &target, parsed.detach) {
        return 0;
    }

    match open_with_fallback_fm(&target.dir) {
        Ok(()) => 0,
        Err(err) => {
            eprintln!("paithosh file: {err}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn s(items: &[&str]) -> Vec<String> {
        items.iter().map(|v| v.to_string()).collect()
    }

    fn make_temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("paithosh-open-file-{label}-{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn parses_args_correctly() {
        assert_eq!(parse_args(&s(&["--help"])), ParseResult::Help);
        assert_eq!(
            parse_args(&s(&[])),
            ParseResult::Args(FileArgs {
                detach: false,
                target: None,
            })
        );
        assert_eq!(
            parse_args(&s(&["--detach", "./foo"])),
            ParseResult::Args(FileArgs {
                detach: true,
                target: Some("./foo".into()),
            })
        );
        assert_eq!(
            parse_args(&s(&["--", "-weird-dir"])),
            ParseResult::Args(FileArgs {
                detach: false,
                target: Some("-weird-dir".into()),
            })
        );
        assert!(matches!(parse_args(&s(&["--unknown"])), ParseResult::Error(_)));
        assert!(matches!(parse_args(&s(&["a", "b"])), ParseResult::Error(_)));
    }

    #[test]
    fn parses_uris_tilde_and_relative_paths() {
        let cwd = Path::new("/work/project");
        let home = Path::new("/home/tester");

        assert_eq!(
            parse_target_input("file:///home/tester/My%20Skins/A%C3%A9?x=1#top", cwd, Some(home))
                .unwrap(),
            PathBuf::from("/home/tester/My Skins/Aé")
        );
        assert_eq!(
            parse_target_input("file://localhost/tmp/test%20dir", cwd, Some(home)).unwrap(),
            PathBuf::from("/tmp/test dir")
        );
        assert!(parse_target_input("file://otherhost/tmp", cwd, Some(home)).is_err());
        assert_eq!(
            parse_target_input("~", cwd, Some(home)).unwrap(),
            PathBuf::from("/home/tester")
        );
        assert_eq!(
            parse_target_input("~/Downloads", cwd, Some(home)).unwrap(),
            PathBuf::from("/home/tester/Downloads")
        );
        assert_eq!(
            parse_target_input("./sub", cwd, Some(home)).unwrap(),
            PathBuf::from("/work/project/./sub")
        );
    }

    #[test]
    fn resolves_dir_file_and_missing_path() {
        let tmp = make_temp_dir("resolve");
        let file = tmp.join("note.txt");
        fs::write(&file, b"hello").unwrap();

        let dir_res = resolve_target(&tmp).unwrap();
        assert_eq!(dir_res.dir, fs::canonicalize(&tmp).unwrap());
        assert_eq!(dir_res.select, None);

        let file_res = resolve_target(&file).unwrap();
        assert_eq!(file_res.dir, fs::canonicalize(&tmp).unwrap());
        assert_eq!(file_res.select, Some(fs::canonicalize(&file).unwrap()));

        assert!(resolve_target(&tmp.join("does-not-exist")).is_err());
        let _ = fs::remove_dir_all(&tmp);
    }
}
