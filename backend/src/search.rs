use serde::{Deserialize, Serialize};
use std::collections::VecDeque;
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

#[derive(Debug, Deserialize)]
struct RankItem {
    id: String,
    #[serde(default)]
    primary: String,
    #[serde(default)]
    secondary: String,
    #[serde(default)]
    keywords: String,
}

#[derive(Debug, Deserialize)]
struct RankRequest {
    #[serde(default)]
    id: u64,
    #[serde(default = "default_op")]
    op: String,
    #[serde(default)]
    query: String,
    #[serde(default)]
    items: Vec<RankItem>,
    #[serde(default)]
    limit: Option<usize>,
}

fn default_op() -> String {
    "rank".to_string()
}

#[derive(Debug, Serialize, PartialEq, Eq)]
struct RankHit {
    id: String,
    score: i32,
    ranges: Vec<[usize; 2]>,
}

#[derive(Debug, Serialize)]
struct RankResponse {
    id: u64,
    hits: Vec<RankHit>,
}

#[derive(Debug, Serialize)]
struct FileSearchItem {
    name: String,
    path: String,
    is_dir: bool,
    size: u64,
    mtime: f64,
    score: i32,
    ranges: Vec<[usize; 2]>,
}

#[derive(Debug, Serialize)]
struct FileSearchResponse {
    items: Vec<FileSearchItem>,
}

#[derive(Debug, Clone)]
struct WordSpan {
    chars: Vec<char>,
    spans: Vec<[usize; 2]>, // UTF-16 [start, end) per char
}

#[derive(Debug, Clone)]
struct NormField {
    words: Vec<WordSpan>,
    compact_chars: Vec<char>,
    compact_spans: Vec<[usize; 2]>,
    initials_chars: Vec<char>,
    initials_spans: Vec<[usize; 2]>,
    trimmed_span: [usize; 2],
}

fn is_combining_mark(c: char) -> bool {
    matches!(
        c as u32,
        0x0300..=0x036F | 0x1AB0..=0x1AFF | 0x1DC0..=0x1DFF | 0xFE20..=0xFE2F
    )
}

fn fold_char(c: char) -> Option<char> {
    if is_combining_mark(c) {
        return None;
    }
    let ch = match c {
        'A'..='Z' => (c as u8 + 32) as char,
        // Vietnamese + Latin-1 / Latin Extended-A vowels & consonants
        'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' | 'ă' | 'ạ' | 'ả' | 'ấ' | 'ầ' | 'ẩ' | 'ẫ' | 'ậ'
        | 'ắ' | 'ằ' | 'ẳ' | 'ẵ' | 'ặ' | 'À' | 'Á' | 'Â' | 'Ã' | 'Ä' | 'Å' | 'Ă' | 'Ạ' | 'Ả'
        | 'Ấ' | 'Ầ' | 'Ẩ' | 'Ẫ' | 'Ậ' | 'Ắ' | 'Ằ' | 'Ẳ' | 'Ẵ' | 'Ặ' => 'a',
        'è' | 'é' | 'ê' | 'ë' | 'ẹ' | 'ẻ' | 'ẽ' | 'ế' | 'ề' | 'ể' | 'ễ' | 'ệ' | 'È' | 'É'
        | 'Ê' | 'Ë' | 'Ẹ' | 'Ẻ' | 'Ẽ' | 'Ế' | 'Ề' | 'Ể' | 'Ễ' | 'Ệ' => 'e',
        'ì' | 'í' | 'î' | 'ï' | 'ỉ' | 'ị' | 'ĩ' | 'Ì' | 'Í' | 'Î' | 'Ï' | 'Ỉ' | 'Ị' | 'Ĩ' => {
            'i'
        }
        'ò' | 'ó' | 'ô' | 'õ' | 'ö' | 'ø' | 'ơ' | 'ọ' | 'ỏ' | 'ố' | 'ồ' | 'ổ' | 'ỗ' | 'ộ'
        | 'ớ' | 'ờ' | 'ở' | 'ỡ' | 'ợ' | 'Ò' | 'Ó' | 'Ô' | 'Õ' | 'Ö' | 'Ø' | 'Ơ' | 'Ọ' | 'Ỏ'
        | 'Ố' | 'Ồ' | 'Ổ' | 'Ỗ' | 'Ộ' | 'Ớ' | 'Ờ' | 'Ở' | 'Ỡ' | 'Ợ' => 'o',
        'ù' | 'ú' | 'û' | 'ü' | 'ư' | 'ụ' | 'ủ' | 'ũ' | 'ứ' | 'ừ' | 'ử' | 'ữ' | 'ự' | 'Ù'
        | 'Ú' | 'Û' | 'Ü' | 'Ư' | 'Ụ' | 'Ủ' | 'Ũ' | 'Ứ' | 'Ừ' | 'Ử' | 'Ữ' | 'Ự' => 'u',
        'ỳ' | 'ý' | 'ÿ' | 'ỵ' | 'ỷ' | 'ỹ' | 'Ỳ' | 'Ý' | 'Ÿ' | 'Ỵ' | 'Ỷ' | 'Ỹ' => 'y',
        'đ' | 'Đ' | 'ð' | 'Ð' => 'd',
        'ç' | 'Ç' => 'c',
        'ñ' | 'Ñ' => 'n',
        'ß' => 's',
        other => other.to_lowercase().next().unwrap_or(other),
    };
    Some(ch)
}

fn is_separator(c: char) -> bool {
    c.is_whitespace()
        || matches!(
            c,
            '-' | '_' | '.' | '/' | '\\' | ':' | '(' | ')' | '[' | ']' | '{' | '}' | '&' | '+'
                | ',' | ';' | '•' | '|' | '~' | '!' | '?' | '@' | '#' | '$' | '%' | '^' | '*'
                | '=' | '"' | '\'' | '`'
        )
}

fn normalize_field(raw: &str) -> NormField {
    let mut words: Vec<WordSpan> = Vec::new();
    let mut compact_chars: Vec<char> = Vec::new();
    let mut compact_spans: Vec<[usize; 2]> = Vec::new();
    let mut initials_chars: Vec<char> = Vec::new();
    let mut initials_spans: Vec<[usize; 2]> = Vec::new();

    let mut cur_word_chars: Vec<char> = Vec::new();
    let mut cur_word_spans: Vec<[usize; 2]> = Vec::new();

    let mut u16_pos: usize = 0;
    let mut first_non_ws: Option<usize> = None;
    let mut last_non_ws: usize = 0;
    let mut prev_was_lower = false;
    let mut prev_was_sep = true;

    for orig_c in raw.chars() {
        let len16 = orig_c.len_utf16();
        let start = u16_pos;
        let end = u16_pos + len16;
        u16_pos = end;

        if !orig_c.is_whitespace() {
            if first_non_ws.is_none() {
                first_non_ws = Some(start);
            }
            last_non_ws = end;
        }

        if is_combining_mark(orig_c) {
            // Extend the previous char's UTF-16 span so decomposed Vietnamese highlights cleanly
            if let Some(last) = compact_spans.last_mut() {
                last[1] = end;
            }
            if let Some(last) = cur_word_spans.last_mut() {
                last[1] = end;
            }
            if let Some(last) = initials_spans.last_mut()
                && last[1] == start
            {
                last[1] = end;
            }
            continue;
        }

        if is_separator(orig_c) {
            if !cur_word_chars.is_empty() {
                words.push(WordSpan {
                    chars: std::mem::take(&mut cur_word_chars),
                    spans: std::mem::take(&mut cur_word_spans),
                });
            }
            prev_was_sep = true;
            prev_was_lower = false;
            continue;
        }

        let Some(fc) = fold_char(orig_c) else {
            continue;
        };

        let is_camel_boundary = prev_was_lower && orig_c.is_uppercase();
        if is_camel_boundary && !cur_word_chars.is_empty() {
            words.push(WordSpan {
                chars: std::mem::take(&mut cur_word_chars),
                spans: std::mem::take(&mut cur_word_spans),
            });
        }

        if prev_was_sep || is_camel_boundary {
            initials_chars.push(fc);
            initials_spans.push([start, end]);
        }

        cur_word_chars.push(fc);
        cur_word_spans.push([start, end]);
        compact_chars.push(fc);
        compact_spans.push([start, end]);

        prev_was_sep = false;
        prev_was_lower = orig_c.is_lowercase();
    }

    if !cur_word_chars.is_empty() {
        words.push(WordSpan {
            chars: cur_word_chars,
            spans: cur_word_spans,
        });
    }

    let trimmed_span = match first_non_ws {
        Some(s) => [s, last_non_ws],
        None => [0, 0],
    };

    NormField {
        words,
        compact_chars,
        compact_spans,
        initials_chars,
        initials_spans,
        trimmed_span,
    }
}

fn tokenize_query(query: &str) -> Vec<Vec<char>> {
    let mut tokens: Vec<Vec<char>> = Vec::new();
    let mut cur: Vec<char> = Vec::new();
    for c in query.chars() {
        if is_combining_mark(c) {
            continue;
        }
        if is_separator(c) {
            if !cur.is_empty() {
                tokens.push(std::mem::take(&mut cur));
            }
            continue;
        }
        if let Some(fc) = fold_char(c) {
            cur.push(fc);
        }
    }
    if !cur.is_empty() {
        tokens.push(cur);
    }
    tokens
}

fn find_subslice(hay: &[char], needle: &[char]) -> Option<usize> {
    if needle.is_empty() || needle.len() > hay.len() {
        return None;
    }
    hay.windows(needle.len()).position(|w| w == needle)
}

/// Optimal String Alignment (Damerau-Levenshtein) distance with early exit when > 1.
fn is_edit_distance_one(a: &[char], b: &[char]) -> bool {
    let la = a.len();
    let lb = b.len();
    if la.abs_diff(lb) > 1 {
        return false;
    }
    if a == b {
        return false;
    }

    let mut i = 0;
    while i < la && i < lb && a[i] == b[i] {
        i += 1;
    }
    if la == lb {
        // Check single substitution
        if a[i + 1..] == b[i + 1..] {
            return true;
        }
        // Check adjacent transposition
        if i + 1 < la && a[i] == b[i + 1] && a[i + 1] == b[i] && a[i + 2..] == b[i + 2..] {
            return true;
        }
        false
    } else if la + 1 == lb {
        // One insertion in b
        a[i..] == b[i + 1..]
    } else {
        // One deletion in b (la == lb + 1)
        a[i + 1..] == b[i..]
    }
}

fn score_token_on_field(tok: &[char], field: &NormField, allow_fuzzy: bool) -> (i32, Vec<[usize; 2]>) {
    let tlen = tok.len();
    if tlen == 0 || field.compact_chars.is_empty() {
        return (0, Vec::new());
    }

    // 1. Exact compact match (e.g. "wifi" == "Wi-Fi", "vpn" == "VPN")
    if field.compact_chars == tok {
        return (120, vec![field.trimmed_span]);
    }

    // 2. Prefix of compact field (e.g. "wif" -> "Wi-Fi", "mingvan" -> "ming-vanilla")
    if field.compact_chars.starts_with(tok) {
        let span = [field.compact_spans[0][0], field.compact_spans[tlen - 1][1]];
        return (96, vec![span]);
    }

    // 3. Word exact or word prefix match
    for (wi, w) in field.words.iter().enumerate() {
        if w.chars == tok {
            let bonus = if wi == 0 { 10 } else { 4 };
            let span = [w.spans[0][0], w.spans[w.spans.len() - 1][1]];
            return (86 + bonus, vec![span]);
        }
        if w.chars.starts_with(tok) {
            let bonus = if wi == 0 { 6 } else { 0 };
            let span = [w.spans[0][0], w.spans[tlen - 1][1]];
            return (80 + bonus, vec![span]);
        }
    }

    // 4. Contiguous substring in compact field (crosses separators like "gvan" in "ming-vanilla")
    if let Some(pos) = find_subslice(&field.compact_chars, tok) {
        let pos_penalty = (pos as i32).min(16);
        let span = [
            field.compact_spans[pos][0],
            field.compact_spans[pos + tlen - 1][1],
        ];
        return (68 - pos_penalty / 2, vec![span]);
    }

    // 5. Acronym / initials match (tlen >= 2, e.g. "vsc" -> "VS Code", "otd" -> "OpenTabletDriver")
    if tlen >= 2 && let Some(pos) = find_subslice(&field.initials_chars, tok) {
        let mut ranges = Vec::with_capacity(tlen);
        for k in 0..tlen {
            ranges.push(field.initials_spans[pos + k]);
        }
        let bonus = if pos == 0 { 10 } else { 0 };
        return (58 + bonus, ranges);
    }

    // Short 1-2 char tokens stop here to avoid noisy fuzzy/typo hits
    if tlen < 3 {
        return (0, Vec::new());
    }

    // 6. Fuzzy ordered subsequence (primary field only — never across long keyword bags)
    if allow_fuzzy && let Some((fscore, franges)) = score_fuzzy_subsequence(tok, field) {
        return (fscore, franges);
    }

    // 7. Light typo tolerance (Damerau-Levenshtein == 1)
    let mut best_typo: (i32, Vec<[usize; 2]>) = (0, Vec::new());

    // Check against compact field directly for short single-concept labels like "wfi" -> "Wi-Fi"
    if field.compact_chars.len() <= tlen + 1
        && (tlen >= 4 || (field.compact_chars.len() == 4 && field.compact_chars[0] == tok[0]))
        && is_edit_distance_one(tok, &field.compact_chars)
    {
        best_typo = (44, vec![field.trimmed_span]);
    }

    // Check against each word (exact word or prefix of length tlen for >= 4-char tokens)
    for (wi, w) in field.words.iter().enumerate() {
        let wlen = w.chars.len();
        // For 3-char tokens, only allow missing-char typo against 4-char words (e.g. "wfi" -> "wifi"), not 3-to-3 acronym collisions ("vsc" != "vlc")
        if tlen == 3 && wlen != 4 {
            continue;
        }
        let first_ok = w.chars[0] == tok[0]
            || (wlen >= 2 && tok[0] == w.chars[1] && tok[1] == w.chars[0]);
        if !first_ok {
            continue;
        }
        if is_edit_distance_one(tok, &w.chars) {
            let s = if wi == 0 { 42 } else { 36 };
            if s > best_typo.0 {
                let span = [w.spans[0][0], w.spans[wlen - 1][1]];
                best_typo = (s, vec![span]);
            }
        } else if tlen >= 4 && wlen > tlen && is_edit_distance_one(tok, &w.chars[..tlen]) {
            let s = if wi == 0 { 38 } else { 32 };
            if s > best_typo.0 {
                let span = [w.spans[0][0], w.spans[tlen - 1][1]];
                best_typo = (s, vec![span]);
            }
        }
    }

    best_typo
}

fn score_fuzzy_subsequence(tok: &[char], field: &NormField) -> Option<(i32, Vec<[usize; 2]>)> {
    let hay = &field.compact_chars;
    let tlen = tok.len();
    if tlen > hay.len() {
        return None;
    }

    // Build set of word-start indices in compact_chars for boundary bonus
    let mut word_starts: Vec<bool> = vec![false; hay.len()];
    let mut idx = 0;
    for w in &field.words {
        if idx < word_starts.len() {
            word_starts[idx] = true;
        }
        idx += w.chars.len();
    }

    // Greedy forward match preferring word-start hits when the same char appears soon
    let mut matched: Vec<usize> = Vec::with_capacity(tlen);
    let mut hi = 0;
    for &tc in tok {
        let mut found: Option<usize> = None;
        while hi < hay.len() {
            if hay[hi] == tc {
                found = Some(hi);
                hi += 1;
                break;
            }
            hi += 1;
        }
        matched.push(found?);
    }

    let span_len = matched[tlen - 1] - matched[0] + 1;
    let max_allowed_span = tlen * 2 + 2;
    let mut consecutive = 0;
    let mut boundary_hits = 0;
    for (k, &pos) in matched.iter().enumerate() {
        if word_starts[pos] {
            boundary_hits += 1;
        }
        if k > 0 && pos == matched[k - 1] + 1 {
            consecutive += 1;
        }
    }

    // Guard against scattered random subsequence matches
    if span_len > max_allowed_span && boundary_hits < 2 {
        return None;
    }

    let score = 34 + (consecutive as i32) * 4 + (boundary_hits as i32) * 5
        - ((span_len - tlen) as i32).min(16);
    if score < 24 {
        return None;
    }

    let ranges = matched.into_iter().map(|p| field.compact_spans[p]).collect();
    Some((score.min(56), ranges))
}

fn merge_ranges(mut ranges: Vec<[usize; 2]>) -> Vec<[usize; 2]> {
    ranges.retain(|r| r[1] > r[0]);
    if ranges.is_empty() {
        return ranges;
    }
    ranges.sort_unstable_by_key(|r| (r[0], r[1]));
    let mut out: Vec<[usize; 2]> = Vec::with_capacity(ranges.len());
    for r in ranges {
        if let Some(last) = out.last_mut()
            && r[0] <= last[1]
        {
            if r[1] > last[1] {
                last[1] = r[1];
            }
            continue;
        }
        out.push(r);
    }
    out
}

fn score_item(
    tokens: &[Vec<char>],
    joined_compact: &[char],
    primary: &str,
    secondary: &str,
    keywords: &str,
) -> Option<(i32, Vec<[usize; 2]>)> {
    if tokens.is_empty() {
        return Some((1, Vec::new()));
    }

    let f_pri = normalize_field(primary);
    let f_sec = if secondary.is_empty() {
        None
    } else {
        Some(normalize_field(secondary))
    };
    let f_kw = if keywords.is_empty() {
        None
    } else {
        Some(normalize_field(keywords))
    };

    let mut total: i32 = 0;
    let mut pri_ranges: Vec<[usize; 2]> = Vec::new();

    for tok in tokens {
        let (p_score, p_rng) = score_token_on_field(tok, &f_pri, true);
        let s_score = f_sec
            .as_ref()
            .map(|f| (score_token_on_field(tok, f, false).0 * 62) / 100)
            .unwrap_or(0);
        let k_score = f_kw
            .as_ref()
            .map(|f| (score_token_on_field(tok, f, false).0 * 45) / 100)
            .unwrap_or(0);

        let best = p_score.max(s_score).max(k_score);
        if best <= 0 {
            return None;
        }
        total += best;
        if p_score > 0 {
            pri_ranges.extend(p_rng);
        }
    }

    // Multi-token phrase/compact bonus on primary field
    if tokens.len() > 1 && !joined_compact.is_empty() {
        if f_pri.compact_chars == joined_compact {
            total += 40;
            pri_ranges = vec![f_pri.trimmed_span];
        } else if f_pri.compact_chars.starts_with(joined_compact) {
            total += 26;
        } else if find_subslice(&f_pri.compact_chars, joined_compact).is_some() {
            total += 16;
        }
    }

    // Small tie-breaker favoring shorter primary titles when scores are equal
    let len_bonus = (24 - f_pri.compact_chars.len().min(24) as i32) / 4;
    Some((total + len_bonus, merge_ranges(pri_ranges)))
}

fn handle_rank(req: RankRequest) -> RankResponse {
    let tokens = tokenize_query(&req.query);
    let joined_compact: Vec<char> = tokens.iter().flatten().copied().collect();

    let mut scored: Vec<(i32, usize, RankHit)> = Vec::new();
    for (idx, item) in req.items.into_iter().enumerate() {
        if let Some((score, ranges)) = score_item(
            &tokens,
            &joined_compact,
            &item.primary,
            &item.secondary,
            &item.keywords,
        ) {
            scored.push((
                score,
                idx,
                RankHit {
                    id: item.id,
                    score,
                    ranges,
                },
            ));
        }
    }

    scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
    if let Some(lim) = req.limit
        && lim > 0
        && scored.len() > lim
    {
        scored.truncate(lim);
    }

    RankResponse {
        id: req.id,
        hits: scored.into_iter().map(|(_, _, h)| h).collect(),
    }
}

fn process_daemon_line(trimmed: &str) -> Option<String> {
    if trimmed.is_empty() {
        return None;
    }
    match serde_json::from_str::<RankRequest>(trimmed) {
        Ok(req) => {
            if req.op == "quit" {
                return Some(String::new());
            }
            let resp = handle_rank(req);
            serde_json::to_string(&resp).ok()
        }
        Err(err) => Some(format!("{{\"id\":0,\"hits\":[],\"error\":{:?}}}", err.to_string())),
    }
}

fn run_daemon() -> i32 {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if let Some(resp) = process_daemon_line(line.trim()) {
            if resp.is_empty() {
                break;
            }
            let _ = out.write_all(resp.as_bytes());
            let _ = out.write_all(b"\n");
            let _ = out.flush();
        }
    }
    0
}

pub fn run_worker(_args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    let Some(rx) = ctx.rx.as_ref() else {
        return 0;
    };
    while !ctx.is_stopped() {
        let Ok(line) = rx.recv() else { break };
        if let Some(resp) = process_daemon_line(line.trim()) {
            if resp.is_empty() {
                break;
            }
            ctx.emit(&resp);
        }
    }
    0
}

fn run_rank_oneshot() -> i32 {
    let mut input = String::new();
    if io::stdin().read_line(&mut input).is_err() && input.is_empty() {
        eprintln!("paithosh search rank: failed to read stdin");
        return 1;
    }
    // Read any remaining stdin lines for multi-line JSON
    let _ = io::Read::read_to_string(&mut io::stdin(), &mut input);
    match serde_json::from_str::<RankRequest>(input.trim()) {
        Ok(req) => {
            let resp = handle_rank(req);
            match serde_json::to_string(&resp) {
                Ok(s) => {
                    println!("{s}");
                    0
                }
                Err(e) => {
                    eprintln!("paithosh search rank: serialize error: {e}");
                    1
                }
            }
        }
        Err(e) => {
            eprintln!("paithosh search rank: invalid JSON: {e}");
            2
        }
    }
}

fn search_files(
    root_dir: &Path,
    query: &str,
    show_hidden: bool,
    max_depth: usize,
    limit: usize,
) -> Result<Vec<FileSearchItem>, String> {
    if !root_dir.is_dir() {
        return Err(format!("Directory not found: {}", root_dir.display()));
    }
    let tokens = tokenize_query(query);
    let joined_compact: Vec<char> = tokens.iter().flatten().copied().collect();

    // BFS walk bounded by max_depth and a generous scan cap so huge trees stay responsive
    // ponytail: fixed 8000-entry scan cap; raise or make configurable if searching massive monorepos
    const MAX_SCANNED: usize = 8000;
    let mut scanned = 0usize;
    let mut queue: VecDeque<(PathBuf, usize)> = VecDeque::new();
    queue.push_back((root_dir.to_path_buf(), 1));

    let mut matches: Vec<FileSearchItem> = Vec::new();

    while let Some((dir, depth)) = queue.pop_front() {
        if depth > max_depth || scanned >= MAX_SCANNED {
            break;
        }
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            if scanned >= MAX_SCANNED {
                break;
            }
            let name_os = entry.file_name();
            let name = name_os.to_string_lossy().into_owned();
            if !show_hidden && name.starts_with('.') {
                continue;
            }
            scanned += 1;

            let path = entry.path();
            let Ok(meta) = fs::metadata(&path) else {
                continue;
            };
            let is_dir = meta.is_dir();

            if let Some((score, ranges)) = score_item(&tokens, &joined_compact, &name, "", "") {
                let mtime = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_secs_f64())
                    .unwrap_or(0.0);
                matches.push(FileSearchItem {
                    name,
                    path: path.to_string_lossy().into_owned(),
                    is_dir,
                    size: if is_dir { 0 } else { meta.len() },
                    mtime,
                    score,
                    ranges,
                });
            }

            if is_dir && depth < max_depth {
                queue.push_back((path, depth + 1));
            }
        }
    }

    matches.sort_by(|a, b| {
        b.score
            .cmp(&a.score)
            .then_with(|| b.is_dir.cmp(&a.is_dir))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    if limit > 0 && matches.len() > limit {
        matches.truncate(limit);
    }
    Ok(matches)
}

fn run_files(args: &[String]) -> i32 {
    if args.len() < 2 {
        eprintln!(
            "Usage: paithosh search files <dir> <query> [--hidden] [--max-depth N] [--limit N]"
        );
        return 2;
    }
    let dir = Path::new(&args[0]);
    let query = &args[1];
    let mut show_hidden = false;
    let mut max_depth: usize = 4;
    let mut limit: usize = 150;

    let mut i = 2;
    while i < args.len() {
        match args[i].as_str() {
            "--hidden" => show_hidden = true,
            "--max-depth" if i + 1 < args.len() => {
                i += 1;
                if let Ok(v) = args[i].parse::<usize>() {
                    max_depth = v.clamp(1, 10);
                }
            }
            "--limit" if i + 1 < args.len() => {
                i += 1;
                if let Ok(v) = args[i].parse::<usize>() {
                    limit = v.clamp(1, 1000);
                }
            }
            _ => {}
        }
        i += 1;
    }

    match search_files(dir, query, show_hidden, max_depth, limit) {
        Ok(items) => {
            let resp = FileSearchResponse { items };
            match serde_json::to_string(&resp) {
                Ok(s) => {
                    println!("{s}");
                    0
                }
                Err(e) => {
                    eprintln!("paithosh search files: serialize error: {e}");
                    1
                }
            }
        }
        Err(e) => {
            eprintln!("{e}");
            1
        }
    }
}

fn print_help() {
    println!(
        "paithosh search — Smart fuzzy/diacritic/acronym search engine\n\n\
         USAGE:\n\
           paithosh search daemon\n\
           paithosh search rank            (reads JSON request from stdin)\n\
           paithosh search files <dir> <query> [--hidden] [--max-depth N] [--limit N]"
    );
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        print_help();
        return 2;
    }
    match args[0].as_str() {
        "-h" | "--help" => {
            print_help();
            0
        }
        "daemon" => run_daemon(),
        "rank" => run_rank_oneshot(),
        "files" => run_files(&args[1..]),
        other => {
            eprintln!("paithosh search: unknown mode '{other}' (try --help)");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rank_simple(query: &str, items: &[(&str, &str, &str, &str)]) -> Vec<RankHit> {
        let req = RankRequest {
            id: 1,
            op: "rank".to_string(),
            query: query.to_string(),
            items: items
                .iter()
                .map(|(id, p, s, k)| RankItem {
                    id: (*id).to_string(),
                    primary: (*p).to_string(),
                    secondary: (*s).to_string(),
                    keywords: (*k).to_string(),
                })
                .collect(),
            limit: None,
        };
        handle_rank(req).hits
    }

    #[test]
    fn separator_folding_wifi_matches_wi_fi() {
        let hits = rank_simple(
            "wifi",
            &[
                ("wifi", "Wi-Fi", "Wireless networks", "network internet"),
                ("vpn", "VPN & Proxy", "WireGuard tunnels", "proxy"),
            ],
        );
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].id, "wifi");
        assert_eq!(hits[0].ranges, vec![[0, 5]]);
    }

    #[test]
    fn vietnamese_diacritics_and_d_stroke_highlight_ranges() {
        let hits = rank_simple(
            "tien dien",
            &[
                ("bill", "Tiền điện tháng 12.pdf", "", ""),
                ("other", "wallpaper.png", "", ""),
            ],
        );
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].id, "bill");
        // "Tiền" = [0, 4], "điện" = [5, 9]
        assert_eq!(hits[0].ranges, vec![[0, 4], [5, 9]]);
    }

    #[test]
    fn acronym_matches_vsc_and_camel_case_otd() {
        let hits = rank_simple(
            "vsc",
            &[
                ("code", "VS Code", "Code Editor", "dev"),
                ("vlc", "VLC Media Player", "Video", "media"),
            ],
        );
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].id, "code");

        let hits2 = rank_simple(
            "otd",
            &[("tab", "OpenTabletDriver", "osu! tablet", "input")],
        );
        assert_eq!(hits2.len(), 1);
        assert_eq!(hits2[0].id, "tab");
    }

    #[test]
    fn typo_tolerance_mint_and_wfi_without_noise() {
        let hits = rank_simple(
            "mint",
            &[
                ("ming", "ming-vanilla", "", ""),
                ("wall", "Wallpapers", "", ""),
            ],
        );
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].id, "ming");

        let hits_wfi = rank_simple(
            "wfi",
            &[
                ("wifi", "Wi-Fi", "", ""),
                ("sound", "Sound & Audio", "", ""),
            ],
        );
        assert_eq!(hits_wfi.len(), 1);
        assert_eq!(hits_wfi[0].id, "wifi");
    }

    #[test]
    fn exact_and_prefix_rank_above_substring_and_typo() {
        let hits = rank_simple(
            "code",
            &[
                ("typo", "Cade", "", ""),
                ("sub", "Decode Tool", "", ""),
                ("word", "VS Code", "", ""),
                ("exact", "Code", "", ""),
            ],
        );
        let ids: Vec<&str> = hits.iter().map(|h| h.id.as_str()).collect();
        assert_eq!(ids, vec!["exact", "word", "sub", "typo"]);
    }

    #[test]
    fn short_two_char_query_does_not_fuzzy_match_unrelated_files() {
        let hits = rank_simple(
            "al",
            &[
                ("wall", "Wallpapers", "", ""),
                ("pw", "paithon_world", "", ""),
            ],
        );
        let ids: Vec<&str> = hits.iter().map(|h| h.id.as_str()).collect();
        assert_eq!(ids, vec!["wall"]);
    }

    #[test]
    fn vpn_does_not_false_match_unrelated_keyword_bags() {
        let hits = rank_simple(
            "vpn",
            &[
                ("vpn", "VPN & Proxy", "WireGuard tunnels", "vpn wireguard proxy"),
                ("sound", "Sound & Audio", "Output volume", "speaker headphone pipewire sink audio"),
                ("input", "Input", "Tablet", "preview pen binding"),
                ("acc", "Video Codec", "Hardware encoder", "vaapi nvenc libx264"),
            ],
        );
        let ids: Vec<&str> = hits.iter().map(|h| h.id.as_str()).collect();
        assert_eq!(ids, vec!["vpn"]);
    }

    #[test]
    fn recursive_file_search_ranks_and_respects_hidden() {
        let base = std::env::temp_dir().join(format!(
            "paithosh_search_test_{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("sub")).unwrap();
        fs::write(base.join("ming-vanilla.txt"), b"x").unwrap();
        fs::write(base.join("sub").join(".ming-hidden"), b"x").unwrap();
        fs::write(base.join("sub").join("other.txt"), b"x").unwrap();

        let res = search_files(&base, "mint", false, 4, 50).unwrap();
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].name, "ming-vanilla.txt");

        let res_hidden = search_files(&base, "ming", true, 4, 50).unwrap();
        assert_eq!(res_hidden.len(), 2);

        let _ = fs::remove_dir_all(&base);
    }
}
