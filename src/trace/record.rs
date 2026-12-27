//! The record reader, `record [--settled]` (the kit's ADR-0036, the kit's
//! ADR-0044 and the kit's ADR-0045): each review area's earned record, computed on read and stored
//! nowhere, ported line for line from `trace.sh`'s `trace_record` (PRD-18
//! wave 2, T-119).
//!
//! A LANDING is a `merge.land` with outcome `landed` and a `data.merge_sha`,
//! the latest one per PR subject; its paths are its merge commit's diff
//! against its first parent, read from git in the caller's checkout. The
//! review areas are the lens slicer's (`lens-slice.sh --areas`, beside the
//! forwarding `trace.sh`). An area counts its most recent 20 landings; the
//! ones inside the fix window are in the window, the ones with a
//! `merge.outcome` are mistakes, and a mistake is missed unless a kit
//! finding rejected at triage named one of its files (a failed QA always
//! is). `--settled` counts each area's 20 most recent settled landings,
//! digits only, for the risk rule.

use super::read::{days, envelope, tr_str, tr_unesc};
use super::sh::{byte_records, find, first_line, out, today, Sh};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::process::{Command, Stdio};

/// How many landings an area's record counts.
const LANDINGS: usize = 20;
/// The fix window when the policy names none.
pub const FIX_WINDOW_DEFAULT: i64 = 30;

/// `trace_fix_window`: the policy's whole number of days from 1, else 30,
/// with one note for a value that is not one.
pub fn fix_window(sh: &Sh) -> i64 {
    let v = sh.var("TRACE_FIX_WINDOW_DAYS");
    if v.is_empty() {
        return FIX_WINDOW_DEFAULT;
    }
    if v.bytes().all(|b| b.is_ascii_digit()) {
        let n = v.trim_start_matches('0');
        if !n.is_empty() {
            return n.parse().unwrap_or(FIX_WINDOW_DEFAULT);
        }
    }
    let path = if sh.config_path.is_empty() { "the trace policy file" } else { &sh.config_path };
    eprintln!(
        "trace: TRACE_FIX_WINDOW_DAYS='{v}' in {path} is not a whole number of days from 1 — the {FIX_WINDOW_DEFAULT}-day fix window holds"
    );
    FIX_WINDOW_DEFAULT
}

/// `dstr`: a data key's decoded value, or nothing when it holds a tab or a
/// newline.
pub fn dstr(d: &[u8], key: &str) -> String {
    if d.is_empty() {
        return String::new();
    }
    let mut env = vec![b','];
    env.extend_from_slice(&d[1..]);
    let v = tr_unesc(&tr_str(&env, key));
    if v.contains(&b'\t') || v.contains(&b'\n') {
        return String::new();
    }
    String::from_utf8_lossy(&v).into_owned()
}

/// `tr_data` of a whole line.
pub fn data_of(line: &[u8]) -> &[u8] {
    match find(line, b",\"data\":{") {
        Some(d) if line.len() > d + 8 => &line[d + 8..line.len() - 1],
        _ => b"",
    }
}

fn s(b: Vec<u8>) -> String {
    String::from_utf8_lossy(&b).into_owned()
}

/// The hex value of `"<key>":"[0-9a-f]+"` in a data map.
pub fn hex_value(d: &[u8], key: &str) -> String {
    let needle = format!("\"{key}\":\"");
    let mut from = 0;
    while let Some(i) = find(&d[from..], needle.as_bytes()) {
        let start = from + i + needle.len();
        let n = d[start..].iter().take_while(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(c)).count();
        if n > 0 && d.get(start + n) == Some(&b'"') {
            return String::from_utf8_lossy(&d[start..start + n]).into_owned();
        }
        from = from + i + 1;
    }
    String::new()
}

struct Raise {
    ts: String,
    pr: String,
    id: String,
    path: String,
    run: String,
    where_: String,
    ver: bool,
}

struct Landing {
    ts: String,
    pr: String,
    sha: String,
    vf: String,
    rv: String,
}

/// The `wpath` of a `data.where`: its `:<line>` cut off.
fn wpath(v: &str) -> String {
    let b = v.as_bytes();
    if let Some(c) = b.iter().rposition(|&c| c == b':') {
        let tail = &b[c + 1..];
        if !tail.is_empty() && tail[0].is_ascii_digit() && tail.iter().all(|t| t.is_ascii_digit() || *t == b'-') {
            return v[..c].to_string();
        }
    }
    v.to_string()
}

fn is_finding_id(i: &str) -> bool {
    let i = i.strip_prefix("V-").unwrap_or(i);
    let b = i.as_bytes();
    b.len() >= 3 && b"CHML".contains(&b[0]) && b[1] == b'-' && b[2..].iter().all(u8::is_ascii_digit)
}

fn ratio(n: usize, d: usize) -> String {
    if d == 0 {
        "n/a".into()
    } else {
        format!("{:.2}", n as f64 / d as f64)
    }
}

/// `trace_record`.
pub fn record(sh: &mut Sh, args: &[String]) -> u8 {
    let settled = match args.len() {
        0 => false,
        1 if args[0] == "--settled" => true,
        _ => super::sh::usage(),
    };
    if !sh.dir_or_note() {
        return 0;
    }
    if settled {
        let f = format!("{}/SCHEMA", sh.root);
        let schema = first_line(&f);
        if !schema.is_empty() && schema != sh.tables.schema {
            eprintln!("x  trace: {f} says schema {schema} and this script reads {} — a trace it does not know is not its to judge", sh.tables.schema);
            return 3;
        }
    }
    let slicer = format!("{}/lens-slice.sh", sh.here);
    if !super::sh::is_file(&slicer) {
        eprintln!("trace: record: no lens-slice.sh beside this script — no review areas to count");
        return 0;
    }
    let window = fix_window(sh);

    // The events, read once.
    let mut land: HashMap<String, Landing> = HashMap::new();
    let mut land_order: Vec<String> = Vec::new();
    let mut outcomes: Vec<(String, String, String)> = Vec::new();
    let mut raises: Vec<Raise> = Vec::new();
    let mut triages: Vec<(String, String, String, String)> = Vec::new();
    let mut dismissals: Vec<(String, String, String)> = Vec::new();
    let mut verdicts: Vec<(String, String, String)> = Vec::new();
    let mut fverdicts: Vec<(String, String, String, String)> = Vec::new();
    for f in sh.files("") {
        let bytes = fs::read(&f).unwrap_or_default();
        for line in byte_records(&bytes) {
            let e = envelope(line);
            let k = s(tr_str(e, "kind"));
            let subj = s(tr_str(e, "subject"));
            let t = s(tr_str(e, "ts"));
            let d = data_of(line);
            match k.as_str() {
                "merge.land" if s(tr_str(e, "outcome")) == "landed" => {
                    let m = hex_value(d, "merge_sha");
                    let prev = land.get(&subj).map_or("", |l| l.ts.as_str());
                    if !m.is_empty() && !subj.is_empty() && t.as_str() >= prev {
                        if !land.contains_key(&subj) {
                            land_order.push(subj.clone());
                        }
                        land.insert(subj.clone(), Landing { ts: t, pr: subj, sha: m, vf: dstr(d, "verified"), rv: dstr(d, "reviewed") });
                    }
                }
                "merge.outcome" if !subj.is_empty() => outcomes.push((subj, s(tr_str(e, "outcome")), dstr(d, "files"))),
                "finding.raise" if !subj.is_empty() => {
                    let i = dstr(d, "id");
                    let w = dstr(d, "where");
                    if !i.is_empty() && !w.is_empty() {
                        let ver = i.starts_with("V-") || dstr(d, "agent") == "verifier";
                        raises.push(Raise { ts: t, pr: subj, path: wpath(&w), id: i, run: s(tr_str(e, "run")), where_: w, ver });
                    }
                }
                "finding.triage" if !subj.is_empty() => {
                    let i = dstr(d, "id");
                    if is_finding_id(&i) {
                        triages.push((t, subj, i, s(tr_str(e, "outcome"))));
                    }
                }
                "finding.dismiss" if !subj.is_empty() => {
                    let w = dstr(d, "where");
                    if !w.is_empty() {
                        dismissals.push((t, subj, w));
                    }
                }
                "verify.verdict" if !subj.is_empty() => {
                    let o = s(tr_str(e, "outcome"));
                    let g = dstr(d, "rung");
                    if (o == "pass" || o == "blocked") && (g == "cross-provider" || g == "same-provider") {
                        verdicts.push((t, subj, g));
                    }
                }
                "finding.verify" if !subj.is_empty() => {
                    let o = s(tr_str(e, "outcome"));
                    let i = dstr(d, "id");
                    if (o == "confirmed" || o == "disputed") && is_finding_id(&i) && !i.starts_with("V-") {
                        fverdicts.push((t, subj, i, o));
                    }
                }
                _ => {}
            }
        }
    }
    let landings: Vec<Landing> = land_order.iter().filter_map(|p| land.remove(p)).collect();

    // The merge commits git holds, and each one's paths.
    let mut shas: Vec<String> = landings.iter().map(|l| l.sha.clone()).collect();
    shas.sort();
    shas.dedup();
    let mut have: Vec<String> = Vec::new();
    if !shas.is_empty() {
        let input = format!("{}\n", shas.join("\n"));
        if let Some((_, o)) = cmd_with("git", &["cat-file", "--batch-check=%(objectname) %(objecttype)"], &input) {
            for l in String::from_utf8_lossy(&o).split('\n') {
                let mut it = l.split_whitespace();
                if let (Some(n), Some("commit")) = (it.next(), it.next()) {
                    have.push(n.to_string());
                }
            }
        }
        let gone = shas.len() - have.len().min(shas.len());
        if gone != 0 {
            eprintln!("trace: record: {gone} landing(s) whose merge commit is not in this repository — counted nowhere");
        }
    }
    let mut paths: HashMap<String, Vec<String>> = HashMap::new();
    let mut all_paths: Vec<String> = Vec::new();
    if !have.is_empty() {
        let input = format!("{}\n", have.join("\n"));
        if let Some((_, o)) = cmd_with(
            "git",
            &["-c", "core.quotePath=false", "log", "--stdin", "--no-walk=unsorted", "--diff-merges=first-parent", "--name-only", "--format=@%H"],
            &input,
        ) {
            let mut c = String::new();
            for l in String::from_utf8_lossy(&o).split('\n') {
                if let Some(h) = l.strip_prefix('@').filter(|h| !h.is_empty() && h.bytes().all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())) {
                    c = h.to_string();
                    continue;
                }
                if l.split_whitespace().next().is_none() {
                    continue;
                }
                let p = l.split('\t').next().unwrap_or("").to_string();
                paths.entry(c.clone()).or_default().push(p.clone());
                all_paths.push(p);
            }
        }
    }

    // The areas: every path a landing changed and every raise names, asked of
    // the slicer.
    let mut asked: Vec<String> = all_paths.clone();
    asked.extend(raises.iter().map(|r| r.path.clone()));
    asked.sort();
    asked.dedup();
    let input = if asked.is_empty() { "\n".to_string() } else { format!("{}\n", asked.join("\n")) };
    let mut c = Command::new("sh");
    c.arg(&slicer).arg("--areas").stderr(Stdio::inherit());
    let areas_out = match super::sh::run_with(c, Some(input.as_bytes())) {
        Some((true, o)) => String::from_utf8_lossy(&o).into_owned(),
        _ => return 2,
    };
    let mut order: Vec<String> = Vec::new();
    let mut known: HashSet<String> = HashSet::new();
    let mut inarea: HashSet<(String, String)> = HashSet::new();
    for l in areas_out.split('\n') {
        if l.split_whitespace().next().is_none() {
            continue;
        }
        let mut it = l.split('\t');
        let a = it.next().unwrap_or("").to_string();
        let p = it.next().unwrap_or("").to_string();
        if p.is_empty() {
            if known.insert(a.clone()) {
                order.push(a);
            }
        } else {
            inarea.insert((p, a));
        }
    }

    // A triage pairs with the latest raise of its id on its PR before it.
    let by_pr = |pr: &str| -> Vec<usize> { (0..raises.len()).filter(|&r| raises[r].pr == pr).collect() };
    let latest = |pr: &str, t: &str, by_id: bool, val: &str, pop: i32| -> Option<usize> {
        let mut best: Option<usize> = None;
        for r in by_pr(pr) {
            let x = &raises[r];
            let key = if by_id { &x.id } else { &x.where_ };
            if x.ts.as_str() > t || key != val || (pop >= 0 && i32::from(x.ver) != pop) {
                continue;
            }
            if best.is_none_or(|b| x.ts >= raises[b].ts) {
                best = Some(r);
            }
        }
        best
    };
    let rung = |pr: &str, t: &str, after: bool| -> String {
        let mut best: Option<usize> = None;
        for (v, (vts, vpr, _)) in verdicts.iter().enumerate() {
            if vpr != pr {
                continue;
            }
            if if after { vts.as_str() < t } else { vts.as_str() > t } {
                continue;
            }
            let better = match best {
                None => true,
                Some(b) => {
                    if after {
                        *vts < verdicts[b].0
                    } else {
                        *vts >= verdicts[b].0
                    }
                }
            };
            if better {
                best = Some(v);
            }
        }
        best.map(|b| verdicts[b].2.clone()).unwrap_or_default()
    };
    let mut tri: HashMap<usize, String> = HashMap::new();
    let mut trits: HashMap<usize, String> = HashMap::new();
    for (tts, tpr, tid, tout) in &triages {
        if let Some(r) = latest(tpr, tts, true, tid, -1) {
            if trits.get(&r).is_none_or(|p| tts >= p) {
                trits.insert(r, tts.clone());
                tri.insert(r, tout.clone());
            }
        }
    }
    let mut dism: HashSet<usize> = HashSet::new();
    for (dts, dpr, dw) in &dismissals {
        for pop in 0..=1 {
            let Some(r) = latest(dpr, dts, false, dw, pop) else { continue };
            for y in by_pr(dpr) {
                let ry = &raises[y];
                let rr = &raises[r];
                if y == r || (i32::from(ry.ver) == pop && ry.where_ == rr.where_ && ry.run == rr.run && !rr.run.is_empty()) {
                    dism.insert(y);
                }
            }
        }
    }
    let names = |files: &str, path: &str| !path.is_empty() && format!(" {files} ").contains(&format!(" {path} "));
    let outs_of = |pr: &str| -> Vec<&(String, String, String)> { outcomes.iter().filter(|o| o.0 == pr).collect() };
    let mistake: HashSet<String> = outcomes.iter().map(|o| o.0.clone()).collect();
    let mut vind: HashSet<usize> = HashSet::new();
    for (r, x) in raises.iter().enumerate() {
        if outs_of(&x.pr).iter().any(|o| o.1 != "qa-failed" && names(&o.2, &x.path)) {
            vind.insert(r);
        }
    }
    let mut rr: HashMap<usize, String> = HashMap::new();
    for (r, x) in raises.iter().enumerate() {
        if x.ver {
            rr.insert(r, rung(&x.pr, &x.ts, true));
        }
    }
    let mut missed: HashSet<String> = HashSet::new();
    let mut vcaught: HashSet<(String, String)> = HashSet::new();
    for pr in &mistake {
        for o in outs_of(pr) {
            let mut caught = false;
            if o.1 != "qa-failed" {
                for y in by_pr(pr) {
                    if tri.get(&y).map(String::as_str) != Some("rejected") || !names(&o.2, &raises[y].path) {
                        continue;
                    }
                    if raises[y].ver {
                        vcaught.insert((pr.clone(), rr.get(&y).cloned().unwrap_or_default()));
                    } else {
                        caught = true;
                    }
                }
            }
            if !caught {
                missed.insert(pr.clone());
            }
        }
    }
    let mut fv: HashMap<(usize, String), String> = HashMap::new();
    let mut fvts: HashMap<(usize, String), String> = HashMap::new();
    for (yts, ypr, yid, yout) in &fverdicts {
        let r = latest(ypr, yts, true, yid, 0);
        let g = rung(ypr, yts, true);
        let Some(r) = r else { continue };
        if g.is_empty() {
            continue;
        }
        let key = (r, g);
        if fvts.get(&key).is_none_or(|p| yts >= p) {
            fvts.insert(key.clone(), yts.clone());
            fv.insert(key, yout.clone());
        }
    }
    let label = |r: usize| -> usize {
        let t = tri.get(&r).map(String::as_str);
        if t == Some("accepted") || vind.contains(&r) {
            1
        } else if t == Some("rejected") || dism.contains(&r) {
            2
        } else {
            3
        }
    };

    let now = days(&today());
    let mut text = String::new();
    for a in &order {
        let mut cand: Vec<usize> = Vec::new();
        for (j, l) in landings.iter().enumerate() {
            if paths.get(&l.sha).is_some_and(|ps| ps.iter().any(|p| !p.is_empty() && inarea.contains(&(p.clone(), a.clone())))) {
                cand.push(j);
            }
        }
        cand.sort_by(|&x, &y| {
            let (lx, ly) = (&landings[x], &landings[y]);
            ly.ts.cmp(&lx.ts).then_with(|| lx.pr.cmp(&ly.pr))
        });
        let (mut c, mut w, mut mk, mut km, mut um) = (0usize, 0usize, 0usize, 0usize, 0usize);
        let mut counted: HashSet<String> = HashSet::new();
        let mut cl: Vec<usize> = Vec::new();
        for &j in &cand {
            if c >= LANDINGS {
                break;
            }
            let l = &landings[j];
            let inw = now - days(l.ts.get(..10).unwrap_or("")) < window;
            if settled && inw {
                if missed.contains(&l.pr) {
                    um += 1;
                }
                continue;
            }
            c += 1;
            counted.insert(l.pr.clone());
            cl.push(j);
            if inw {
                w += 1;
            }
            if mistake.contains(&l.pr) {
                mk += 1;
            }
            if missed.contains(&l.pr) {
                km += 1;
            }
        }
        let (mut hu, mut nh, mut ul, mut st, mut shm, mut so) = (0, 0, 0, 0, 0, 0);
        for (r, x) in raises.iter().enumerate() {
            if x.ver || !counted.contains(&x.pr) || !inarea.contains(&(x.path.clone(), a.clone())) {
                continue;
            }
            let t = tri.get(&r).map(String::as_str);
            if t == Some("accepted") || t == Some("rejected") {
                st += 1;
            }
            if dism.contains(&r) {
                shm += 1;
            }
            if vind.contains(&r) {
                so += 1;
            }
            if t == Some("accepted") || vind.contains(&r) {
                hu += 1;
            } else if t == Some("rejected") || dism.contains(&r) {
                nh += 1;
            } else {
                ul += 1;
            }
        }
        if settled {
            text.push_str(&format!("{a} landings {c} missed {km} held {hu} judged {} window-missed {um}\n", hu + nh));
            continue;
        }
        text.push_str(&format!(
            "{a}: landings {c} of {LANDINGS}, in the fix window {w}, mistakes {mk}, missed {km} of {c}, miss rate {}, held up {hu} of {}, not held up {nh}, unlabelled {ul}, precision {}, labels from triage {st}, human {shm}, outcome {so}\n",
            ratio(km, c),
            hu + nh,
            ratio(hu, hu + nh)
        ));
        for g in ["cross-provider", "same-provider"] {
            let (mut n3, mut cf, mut dp) = ([0usize; 4], [0usize; 4], [0usize; 4]);
            for (r, x) in raises.iter().enumerate() {
                if !counted.contains(&x.pr) || !inarea.contains(&(x.path.clone(), a.clone())) {
                    continue;
                }
                if x.ver {
                    if rr.get(&r).map(String::as_str) == Some(g) {
                        n3[label(r)] += 1;
                    }
                } else if let Some(v) = fv.get(&(r, g.to_string())) {
                    if v == "confirmed" {
                        cf[label(r)] += 1;
                    } else {
                        dp[label(r)] += 1;
                    }
                }
            }
            let (mut vc, mut vb) = (0, 0);
            for &j in &cl {
                let l = &landings[j];
                if vcaught.contains(&(l.pr.clone(), g.to_string())) {
                    vc += 1;
                }
                if l.vf == "blocked" && l.rv == "yes" && rung(&l.pr, &l.ts, false) == g {
                    vb += 1;
                }
            }
            text.push_str(&format!(
                "{a} verifier {g}: held up {} of {}, not held up {}, unlabelled {}, precision {}, caught {vc}, blocked where the review passed {vb}; kit findings confirmed: held up {}, not held up {}, unlabelled {}; disputed: held up {}, not held up {}, unlabelled {}\n",
                n3[1],
                n3[1] + n3[2],
                n3[2],
                n3[3],
                ratio(n3[1], n3[1] + n3[2]),
                cf[1],
                cf[2],
                cf[3],
                dp[1],
                dp[2],
                dp[3]
            ));
        }
    }
    out(text.as_bytes());
    0
}

/// A command run in the caller's directory with `input` on stdin, stderr
/// closed: (success, stdout).
pub fn cmd_with(prog: &str, args: &[&str], input: &str) -> Option<(bool, Vec<u8>)> {
    let mut c = Command::new(prog);
    c.args(args).stderr(Stdio::null());
    super::sh::run_with(c, Some(input.as_bytes()))
}
