use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::env::Paths;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RollbackTarget {
    pub ref_name: String,
    pub short_hash: String,
    pub label: String,
}

fn git_stdout(repo_root: &Path, args: &[&str]) -> Option<String> {
    let out = Command::new("git")
        .arg("-C")
        .arg(repo_root)
        .args(args)
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if text.is_empty() { None } else { Some(text) }
}

pub fn current_head_full(repo_root: &Path) -> Option<String> {
    git_stdout(repo_root, &["rev-parse", "HEAD"])
}

pub fn current_head_short(repo_root: &Path) -> Option<String> {
    git_stdout(repo_root, &["rev-parse", "--short", "HEAD"])
}

fn verify_commit(repo_root: &Path, rev: &str) -> Option<(String, String)> {
    let spec = format!("{rev}^{{commit}}");
    let full = git_stdout(repo_root, &["rev-parse", "--verify", &spec])?;
    let short = git_stdout(repo_root, &["rev-parse", "--short", &full])
        .unwrap_or_else(|| full.chars().take(7).collect());
    Some((full, short))
}

fn last_good_path(paths: &Paths) -> PathBuf {
    paths.cache_dir.join("last-good-commit")
}

pub fn save_last_good_commit(paths: &Paths) -> io::Result<()> {
    let Some(head) = current_head_full(&paths.repo_root) else {
        return Ok(());
    };
    fs::create_dir_all(&paths.cache_dir)?;
    fs::write(last_good_path(paths), format!("{head}\n"))
}

pub fn pick_rollback_target(paths: &Paths) -> Option<RollbackTarget> {
    let repo = &paths.repo_root;
    let head_full = current_head_full(repo)?;

    if let Ok(saved) = fs::read_to_string(last_good_path(paths)) {
        let candidate = saved.trim();
        if !candidate.is_empty()
            && let Some((full, short)) = verify_commit(repo, candidate)
            && full != head_full
        {
            return Some(RollbackTarget {
                ref_name: full,
                short_hash: short.clone(),
                label: format!("last good commit ({short})"),
            });
        }
    }

    for pattern in ["[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]*", "v*"] {
        if let Some(tags_raw) = git_stdout(repo, &["tag", "-l", pattern, "--sort=-v:refname"]) {
            for tag in tags_raw.lines().map(str::trim).filter(|t| !t.is_empty()) {
                if let Some((full, short)) = verify_commit(repo, tag)
                    && full != head_full
                {
                    return Some(RollbackTarget {
                        ref_name: tag.to_string(),
                        short_hash: short,
                        label: format!("release {tag}"),
                    });
                }
            }
        }
    }

    if let Some((full, short)) = verify_commit(repo, "HEAD~1")
        && full != head_full
    {
        return Some(RollbackTarget {
            ref_name: "HEAD~1".to_string(),
            short_hash: short,
            label: "previous commit (HEAD~1)".to_string(),
        });
    }

    None
}

fn rollback_worktree_dir(paths: &Paths) -> PathBuf {
    paths.cache_dir.join("rollback-worktree")
}

pub fn cleanup_rollback_worktree(paths: &Paths) {
    let dir = rollback_worktree_dir(paths);
    let _ = Command::new("git")
        .arg("-C")
        .arg(&paths.repo_root)
        .args(["worktree", "remove", "--force"])
        .arg(&dir)
        .output();
    if dir.exists() {
        let _ = fs::remove_dir_all(&dir);
    }
    let _ = Command::new("git")
        .arg("-C")
        .arg(&paths.repo_root)
        .args(["worktree", "prune"])
        .output();
}

pub fn prepare_rollback_worktree(paths: &Paths, target: &RollbackTarget) -> io::Result<PathBuf> {
    fs::create_dir_all(&paths.cache_dir)?;
    cleanup_rollback_worktree(paths);

    let dir = rollback_worktree_dir(paths);
    let out = Command::new("git")
        .arg("-C")
        .arg(&paths.repo_root)
        .args(["worktree", "add", "--detach", "--force"])
        .arg(&dir)
        .arg(&target.ref_name)
        .output()?;

    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr);
        return Err(io::Error::other(format!(
            "git worktree add failed for {}: {}",
            target.ref_name,
            err.trim()
        )));
    }

    let shell_dir = dir.join("shell");
    if !shell_dir.join("shell.qml").is_file() {
        return Err(io::Error::new(
            io::ErrorKind::NotFound,
            format!("Rollback target {} has no shell/shell.qml", target.ref_name),
        ));
    }

    Ok(shell_dir)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_repo(name: &str) -> (PathBuf, Paths) {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let base = env::temp_dir().join(format!(
            "paisho-rollback-test-{name}-{}-{nanos}",
            std::process::id()
        ));
        let repo = base.join("repo");
        let cache = base.join("cache");
        fs::create_dir_all(repo.join("shell")).unwrap();
        fs::create_dir_all(&cache).unwrap();

        run_git(&repo, &["init"]);
        run_git(&repo, &["config", "user.email", "test@paithosh.local"]);
        run_git(&repo, &["config", "user.name", "Paisho Test"]);

        let paths = Paths {
            repo_root: repo.clone(),
            shell_dir: repo.join("shell"),
            blackspace_dir: repo.join("paisho/blackspace"),
            cache_dir: cache,
            runtime_dir: base.join("run"),
        };
        (base, paths)
    }

    fn run_git(repo: &Path, args: &[&str]) {
        let out = Command::new("git").arg("-C").arg(repo).args(args).output().unwrap();
        assert!(
            out.status.success(),
            "git {:?} failed: {}",
            args,
            String::from_utf8_lossy(&out.stderr)
        );
    }

    fn commit_shell(repo: &Path, content: &str, msg: &str) -> String {
        fs::write(repo.join("shell/shell.qml"), content).unwrap();
        run_git(repo, &["add", "shell/shell.qml"]);
        run_git(repo, &["commit", "-m", msg]);
        current_head_full(repo).unwrap()
    }

    #[test]
    fn test_picks_last_good_over_tag_and_parent() {
        let (base, paths) = temp_repo("lastgood");
        let c1 = commit_shell(&paths.repo_root, "// c1", "c1");
        fs::write(last_good_path(&paths), &c1).unwrap();

        let _c2 = commit_shell(&paths.repo_root, "// c2", "c2");
        run_git(&paths.repo_root, &["tag", "v1.5"]);
        let _c3 = commit_shell(&paths.repo_root, "// c3", "c3");

        let picked = pick_rollback_target(&paths).unwrap();
        assert_eq!(picked.ref_name, c1);
        assert!(picked.label.contains("last good commit"));
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_skips_last_good_if_same_as_head_and_picks_prev_tag() {
        let (base, paths) = temp_repo("prevtag");
        let _c1 = commit_shell(&paths.repo_root, "// c1", "c1");
        run_git(&paths.repo_root, &["tag", "v1.5"]);
        let _c2 = commit_shell(&paths.repo_root, "// c2", "c2");
        run_git(&paths.repo_root, &["tag", "v2.0"]);
        save_last_good_commit(&paths).unwrap();

        let picked = pick_rollback_target(&paths).unwrap();
        assert_eq!(picked.ref_name, "v1.5");
        assert_eq!(picked.label, "release v1.5");
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_calver_tags_take_precedence_and_fallback_to_legacy_v_tag() {
        let (base, paths) = temp_repo("calver");
        let _c1 = commit_shell(&paths.repo_root, "// legacy", "c1");
        run_git(&paths.repo_root, &["tag", "v1.12.2"]);
        let _c2 = commit_shell(&paths.repo_root, "// calver 1", "c2");
        run_git(&paths.repo_root, &["tag", "2026.12.18"]);

        // On first CalVer release, rollback falls back to legacy v1.12.2
        let picked_legacy = pick_rollback_target(&paths).unwrap();
        assert_eq!(picked_legacy.ref_name, "v1.12.2");
        assert_eq!(picked_legacy.label, "release v1.12.2");

        // On same-day hotfix, rollback picks 2026.12.18 over v1.12.2
        let _c3 = commit_shell(&paths.repo_root, "// calver hotfix", "c3");
        run_git(&paths.repo_root, &["tag", "2026.12.18.1"]);
        let picked_calver = pick_rollback_target(&paths).unwrap();
        assert_eq!(picked_calver.ref_name, "2026.12.18");
        assert_eq!(picked_calver.label, "release 2026.12.18");
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_falls_back_to_head_tilde_1_when_no_tags() {
        let (base, paths) = temp_repo("headtilde1");
        let _c1 = commit_shell(&paths.repo_root, "// c1", "c1");
        let _c2 = commit_shell(&paths.repo_root, "// c2", "c2");

        let picked = pick_rollback_target(&paths).unwrap();
        assert_eq!(picked.ref_name, "HEAD~1");
        assert_eq!(picked.label, "previous commit (HEAD~1)");
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_worktree_preserves_dirty_working_tree() {
        let (base, paths) = temp_repo("dirty");
        let _c1 = commit_shell(&paths.repo_root, "// good v1\n", "c1");
        let _c2 = commit_shell(&paths.repo_root, "// broken v2\n", "c2");

        let dirty_content = "// uncommitted local edits\n";
        fs::write(paths.repo_root.join("shell/shell.qml"), dirty_content).unwrap();
        fs::write(paths.repo_root.join("untracked-notes.txt"), "keep me\n").unwrap();

        let target = pick_rollback_target(&paths).unwrap();
        let wt_shell = prepare_rollback_worktree(&paths, &target).unwrap();

        assert_eq!(
            fs::read_to_string(wt_shell.join("shell.qml")).unwrap(),
            "// good v1\n"
        );
        assert_eq!(
            fs::read_to_string(paths.repo_root.join("shell/shell.qml")).unwrap(),
            dirty_content
        );
        assert_eq!(
            fs::read_to_string(paths.repo_root.join("untracked-notes.txt")).unwrap(),
            "keep me\n"
        );

        cleanup_rollback_worktree(&paths);
        let _ = fs::remove_dir_all(&base);
    }
}
