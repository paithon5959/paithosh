use std::fs;
use std::io::{self, Read};
use std::path::PathBuf;

use crate::util;

pub fn is_valid_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    if bytes.is_empty() || bytes.len() > 48 {
        return false;
    }
    let first = bytes[0];
    if !(first.is_ascii_lowercase() || first.is_ascii_digit()) {
        return false;
    }
    bytes
        .iter()
        .all(|&b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

fn config_path(id: &str) -> PathBuf {
    util::config_home()
        .join("paithosh")
        .join("modules")
        .join(format!("{id}.json"))
}

pub fn get_config(id: &str) -> Result<String, String> {
    if !is_valid_id(id) {
        return Err(format!("invalid module config id '{id}'"));
    }
    let path = config_path(id);
    match fs::read_to_string(&path) {
        Ok(txt) => {
            let trimmed = txt.trim();
            if trimmed.is_empty() {
                Ok("{}".to_string())
            } else {
                Ok(trimmed.to_string())
            }
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok("{}".to_string()),
        Err(e) => Err(format!("failed reading {}: {e}", path.display())),
    }
}

pub fn set_config(id: &str, raw_json: &str) -> Result<(), String> {
    if !is_valid_id(id) {
        return Err(format!("invalid module config id '{id}'"));
    }
    let val: serde_json::Value =
        serde_json::from_str(raw_json.trim()).map_err(|e| format!("invalid JSON payload: {e}"))?;
    if !val.is_object() {
        return Err("module config payload must be a JSON object".to_string());
    }
    let formatted =
        serde_json::to_string_pretty(&val).map_err(|e| format!("failed formatting JSON: {e}"))?;
    let path = config_path(id);
    util::force_atomic_write_text(&path, &(formatted + "\n"))
        .map_err(|e| format!("failed writing {}: {e}", path.display()))
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() || args[0] == "-h" || args[0] == "--help" {
        println!(
            "Usage:\n  paithosh module-config get <id>\n  paithosh module-config set <id> [json | -]"
        );
        return if args.is_empty() { 2 } else { 0 };
    }

    let action = args[0].as_str();
    let Some(id) = args.get(1).map(|s| s.as_str()) else {
        eprintln!("paithosh module-config: missing module <id>");
        return 2;
    };

    match action {
        "get" => match get_config(id) {
            Ok(out) => {
                println!("{out}");
                0
            }
            Err(e) => {
                eprintln!("paithosh module-config: {e}");
                2
            }
        },
        "set" => {
            let payload = if let Some(arg_json) = args.get(2)
                && arg_json != "-"
            {
                arg_json.clone()
            } else {
                let mut buf = String::new();
                if let Err(e) = io::stdin().read_to_string(&mut buf) {
                    eprintln!("paithosh module-config: failed reading stdin: {e}");
                    return 2;
                }
                buf
            };
            match set_config(id, &payload) {
                Ok(()) => 0,
                Err(e) => {
                    eprintln!("paithosh module-config: {e}");
                    2
                }
            }
        }
        other => {
            eprintln!("paithosh module-config: unknown action '{other}'");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_validate_id() {
        assert!(is_valid_id("music"));
        assert!(is_valid_id("vtest-api_01"));
        assert!(!is_valid_id(""));
        assert!(!is_valid_id("../etc/passwd"));
        assert!(!is_valid_id("BadUpper"));
        assert!(!is_valid_id("-leading-dash"));
        assert!(!is_valid_id(&"a".repeat(49)));
    }
}
