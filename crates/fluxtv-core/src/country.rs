//! Groups provider categories by country.
//!
//! Providers send no country field, only category titles such as `UK| SPORTS`, `NORWAY HD & HEVC`
//! or `AR| EGYPT`. The prefixes are not ISO codes: depending on the provider `AR` means "Arabic",
//! `SK` "South Korea" and `IS` "Israel". So the whole list is read together:
//!
//! 1. A flag emoji, or a well-known prefix (`UK`, `US`, `DE`, ...), decides on its own.
//! 2. Otherwise countries named in the title win (`SK| SOUTH KOREA`, `ASIA | INDIA NEWS`).
//! 3. Otherwise the prefix takes its meaning from sibling categories that do name a country
//!    (`IS| ISRAEL HD` explains `IS| YES BOXES`), and only then from the ISO code.
//!
//! Categories that fit no country (`24/7 DRAMA`, `EXYU| SPORTSKI KANALI`) are left out.

use std::collections::{BTreeMap, HashMap};
use std::sync::OnceLock;

use crate::models::{Category, Country};
use crate::search::normalize;

/// ISO 3166 code, display name, other prefixes, other names (normalized, `,`-separated).
/// `XK` (Kosovo) is the usual user-assigned code; Kurdistan has none, so it uses a longer id.
type Entry = (&'static str, &'static str, &'static str, &'static str);

#[rustfmt::skip]
const COUNTRIES: &[Entry] = &[
    ("AF", "Afghanistan", "afg", "afghan"),
    ("AL", "Albania", "alb", "shqiperia,albanian"),
    ("DZ", "Algeria", "dza,alg", "algerie"),
    ("AD", "Andorra", "and", ""),
    ("AO", "Angola", "ago,ang", ""),
    ("AR", "Argentina", "arg", "arg"),
    ("AM", "Armenia", "arm", "armenian"),
    ("AU", "Australia", "aus", ""),
    ("AT", "Austria", "aut", "osterreich"),
    ("AZ", "Azerbaijan", "aze", "azerbaycan"),
    ("BH", "Bahrain", "bhr", ""),
    ("BD", "Bangladesh", "bgd,ban", "bangla,bengali"),
    ("BY", "Belarus", "blr", ""),
    ("BE", "Belgium", "bel", "belgie,belgique"),
    ("BO", "Bolivia", "bol", ""),
    ("BA", "Bosnia and Herzegovina", "bih,bos", "bosnia,bosna"),
    ("BR", "Brazil", "bra", "brasil"),
    ("BG", "Bulgaria", "bgr,bul", ""),
    ("KH", "Cambodia", "khm", ""),
    ("CM", "Cameroon", "cmr", "cameroun"),
    ("CA", "Canada", "can", ""),
    ("CV", "Cape Verde", "cpv", "cabo verde"),
    ("CL", "Chile", "chl", ""),
    ("CN", "China", "chn", "chinese"),
    ("CO", "Colombia", "col", ""),
    ("CD", "Congo (DRC)", "cod", "congo,dr congo,rdc"),
    ("CR", "Costa Rica", "cri", ""),
    ("HR", "Croatia", "hrv,cro", "hrvatska"),
    ("CU", "Cuba", "cub", ""),
    ("CY", "Cyprus", "cyp", ""),
    ("CZ", "Czechia", "cze", "czech republic,czech,cesko"),
    ("DK", "Denmark", "dnk,den", "danmark,danish"),
    ("DO", "Dominican Republic", "dom", "republica dominicana,r dominicana,dominicana"),
    ("EC", "Ecuador", "ecu", ""),
    ("EG", "Egypt", "egy", "egypte"),
    ("SV", "El Salvador", "slv", "salvador"),
    ("ER", "Eritrea", "eri", ""),
    ("EE", "Estonia", "est", "eesti"),
    ("ET", "Ethiopia", "eth", "ethopia"),
    ("FO", "Faroe Islands", "fro", "faroe"),
    ("FI", "Finland", "fin", "suomi,finnish"),
    ("FR", "France", "fra", ""),
    ("GE", "Georgia", "geo", ""),
    ("DE", "Germany", "deu,ger", "deutschland"),
    ("GH", "Ghana", "gha", ""),
    ("GR", "Greece", "grc,gre", "hellas,ελλαδα"),
    ("GT", "Guatemala", "gtm", ""),
    ("GN", "Guinea", "gin", "guinee"),
    ("HT", "Haiti", "hti", ""),
    ("HN", "Honduras", "hnd", ""),
    ("HK", "Hong Kong", "hkg", "hongkong"),
    ("HU", "Hungary", "hun", "magyar"),
    ("IS", "Iceland", "isl,ice", "island"),
    ("IN", "India", "ind", "indian,hindi,bollywood,tamil,telugu,telegu,malayalam,kannada,marathi,gujarati,punjabi,bhojpuri"),
    ("ID", "Indonesia", "idn,indo", ""),
    ("IR", "Iran", "irn", "persian,farsi"),
    ("IQ", "Iraq", "irq", ""),
    ("IE", "Ireland", "irl,ire", ""),
    ("IL", "Israel", "isr", "hebrew"),
    ("IT", "Italy", "ita", "italia"),
    ("CI", "Ivory Coast", "civ", "cote d ivoire"),
    ("JM", "Jamaica", "jam", ""),
    ("JP", "Japan", "jpn,jap", ""),
    ("JO", "Jordan", "jor", ""),
    ("KZ", "Kazakhstan", "kaz", "kazachstan"),
    ("KE", "Kenya", "ken", ""),
    ("XK", "Kosovo", "ksv,kos,rks", "kosova"),
    ("KURD", "Kurdistan", "krd,kur", "kurdish,kurd"),
    ("KW", "Kuwait", "kwt,kuw", ""),
    ("KG", "Kyrgyzstan", "kgz", ""),
    ("LA", "Laos", "lao", ""),
    ("LV", "Latvia", "lva", "latvija"),
    ("LB", "Lebanon", "lbn,leb", "liban"),
    ("LY", "Libya", "lby", "libye"),
    ("LT", "Lithuania", "ltu,lit", "lietuva"),
    ("LU", "Luxembourg", "lux", ""),
    ("MY", "Malaysia", "mys,mal", ""),
    ("ML", "Mali", "mli", ""),
    ("MT", "Malta", "mlt", ""),
    ("MR", "Mauritania", "mrt", "mauritanie"),
    ("MU", "Mauritius", "mus", ""),
    ("MX", "Mexico", "mex", ""),
    ("MD", "Moldova", "mda", ""),
    ("MN", "Mongolia", "mng", ""),
    ("ME", "Montenegro", "mne", "crna gora"),
    ("MA", "Morocco", "mar,mor", "maroc"),
    ("MZ", "Mozambique", "moz", ""),
    ("MM", "Myanmar", "mmr", "burma"),
    ("NP", "Nepal", "npl,nep", ""),
    ("NL", "Netherlands", "nld,ned,hol", "nederland,holland"),
    ("NZ", "New Zealand", "nzl", ""),
    ("NI", "Nicaragua", "nic", ""),
    ("NG", "Nigeria", "nga", ""),
    ("MK", "North Macedonia", "mkd,mac", "macedonia,makedonija"),
    ("NO", "Norway", "nor", "norge,norwegian"),
    ("OM", "Oman", "omn", ""),
    ("PK", "Pakistan", "pak", "pakistani,urdu"),
    ("PS", "Palestine", "pse,pal", "palastina,palestina"),
    ("PA", "Panama", "pan", ""),
    ("PY", "Paraguay", "pry", ""),
    ("PE", "Peru", "per", ""),
    ("PH", "Philippines", "phl,phi", "filipino,pinoy"),
    ("PL", "Poland", "pol", "polska"),
    ("PT", "Portugal", "prt,por", ""),
    ("PR", "Puerto Rico", "pri", ""),
    ("QA", "Qatar", "qat", ""),
    ("RO", "Romania", "rou,rom", ""),
    ("RU", "Russia", "rus", "россия"),
    ("SA", "Saudi Arabia", "sau,ksa", "saudi,saudia arabia,ksa"),
    ("SN", "Senegal", "sen", ""),
    ("RS", "Serbia", "srb,ser", "srbija"),
    ("SG", "Singapore", "sgp,sin", ""),
    ("SK", "Slovakia", "svk", "slovensko"),
    ("SI", "Slovenia", "svn,slo", "slovenija"),
    ("SO", "Somalia", "som", "somali"),
    ("ZA", "South Africa", "zaf,rsa", ""),
    ("KR", "South Korea", "kor", "korea,korean"),
    ("ES", "Spain", "esp,spa", "espana"),
    ("LK", "Sri Lanka", "lka", "sinhala"),
    ("SD", "Sudan", "sdn,sud", "soudan"),
    ("SR", "Suriname", "sur", ""),
    ("SE", "Sweden", "swe", "sverige,swedish"),
    ("CH", "Switzerland", "che,sui", "schweiz,suisse"),
    ("SY", "Syria", "syr", "syrie"),
    ("TW", "Taiwan", "twn,tai", ""),
    ("TJ", "Tajikistan", "tjk", ""),
    ("TZ", "Tanzania", "tza,tan", ""),
    ("TH", "Thailand", "tha", ""),
    ("TT", "Trinidad and Tobago", "tto", "trinidad"),
    ("TN", "Tunisia", "tun", "tunisie"),
    ("TR", "Turkey", "tur", "turkiye,turkish"),
    ("TM", "Turkmenistan", "tkm", ""),
    ("UG", "Uganda", "uga", ""),
    ("UA", "Ukraine", "ukr", ""),
    ("AE", "United Arab Emirates", "are,uae", "uae,emirates"),
    ("GB", "United Kingdom", "gbr,uk,eng", "uk,great britain,britain,england,scotland,wales,northern ireland"),
    ("US", "United States", "usa", "usa"),
    ("UY", "Uruguay", "ury,uru", ""),
    ("UZ", "Uzbekistan", "uzb", ""),
    ("VE", "Venezuela", "ven", ""),
    ("VN", "Vietnam", "vnm,vie", "viet nam"),
    ("YE", "Yemen", "yem", ""),
];

/// Prefixes that mean the same with every provider, so nothing in the title overrides them
/// (`US| GEORGIA` is the state).
const STRONG: &[&str] = &[
    "uk", "gb", "us", "usa", "ca", "au", "nz", "de", "fr", "nl", "be", "it", "es", "pt", "at", "se", "no", "dk",
    "fi", "pl", "cz", "hu", "ro", "bg", "gr", "tr", "br", "mx", "ru", "jp",
];

/// Prefixes that stand for a region or a theme. Only a country named in the title counts.
const REGIONS: &[&str] = &["eu", "lat", "latam", "afr", "asia", "crb", "car", "exyu", "yu", "mena", "int", "world"];

/// ISO codes that providers rarely use for that country: `AR` Arabic, `MU` music.
const NOT_ISO: &[&str] = &["ar", "mu"];

/// Phrases that contain a country's name but are something else.
const NOT_NAMES: &[&str] = &["new mexico", "new england"];

/// A prefix whose siblings name more countries than this is a region (`AR| EGYPT`, `AR| IRAQ`, ...).
const MAX_PREFIX_COUNTRIES: usize = 3;

/// Longest name or phrase in the tables, in words.
const MAX_PHRASE_WORDS: usize = 4;

/// Lookup tables from normalized codes and names to an index in [`COUNTRIES`].
struct Tables {
    codes: HashMap<String, usize>,
    names: HashMap<String, Option<usize>>,
}

fn tables() -> &'static Tables {
    static TABLES: OnceLock<Tables> = OnceLock::new();
    TABLES.get_or_init(|| {
        let mut codes = HashMap::new();
        let mut names: HashMap<String, Option<usize>> = NOT_NAMES.iter().map(|n| (n.to_string(), None)).collect();
        for (i, (code, name, prefixes, aliases)) in COUNTRIES.iter().enumerate() {
            codes.insert(code.to_lowercase(), i);
            codes.extend(prefixes.split(',').filter(|p| !p.is_empty()).map(|p| (p.to_string(), i)));
            names.insert(normalize(name), Some(i));
            names.extend(aliases.split(',').filter(|a| !a.is_empty()).map(|a| (a.to_string(), Some(i))));
        }
        Tables { codes, names }
    })
}

/// The short code in front of a title: `UK| X`, `|UK| X`, `[UK] X`, `UK: X`, `UK - X`.
fn prefix(title: &str) -> Option<String> {
    let t = title.trim().trim_start_matches(['|', '[', '(', '┃']);
    let end = t.find(['|', ':', ']', ')', '┃', '▎', '✪', '★', '•']).into_iter().chain(t.find(" - ")).min()?;
    let p = normalize(&t[..end]);
    (!p.contains(' ') && (2..=5).contains(&p.chars().count())).then_some(p)
}

/// Whether the prefix only abbreviates the title: `HR| HORSE RACING` is not Croatian.
fn is_abbreviation(prefix: &str, title: &str) -> bool {
    let text = normalize(title);
    let rest = text.strip_prefix(prefix).unwrap_or(&text);
    let initials: String = rest.split_whitespace().filter_map(|w| w.chars().next()).collect();
    initials == prefix
}

/// Country of the first flag emoji (a pair of regional indicator letters).
fn flag(title: &str) -> Option<usize> {
    let letter = |c: char| {
        let n = (c as u32).checked_sub(0x1F1E6)?;
        (n < 26).then(|| (b'a' + n as u8) as char)
    };
    let chars: Vec<char> = title.chars().collect();
    chars.windows(2).find_map(|w| {
        let code: String = [letter(w[0])?, letter(w[1])?].iter().collect();
        tables().codes.get(&code).copied()
    })
}

/// Countries named in the title, longest phrase first (`SOUTH SUDAN` before `SUDAN`).
fn named(title: &str) -> Vec<usize> {
    let text = normalize(title);
    let words: Vec<&str> = text.split(' ').collect();
    let mut out = Vec::new();
    let mut i = 0;
    while i < words.len() {
        let longest = MAX_PHRASE_WORDS.min(words.len() - i);
        let hit = (1..=longest).rev().find_map(|n| Some((n, *tables().names.get(&words[i..i + n].join(" "))?)));
        let Some((n, country)) = hit else {
            i += 1;
            continue;
        };
        if let Some(c) = country && !out.contains(&c) {
            out.push(c);
        }
        i += n;
    }
    out
}

/// Indexes into [`COUNTRIES`] for every title, in order. Usually zero or one per title.
fn classify(titles: &[&str]) -> Vec<Vec<usize>> {
    let parsed: Vec<(Option<String>, Vec<usize>)> = titles.iter().map(|t| (prefix(t), named(t))).collect();
    // What each prefix stands for according to the titles that name a country, in list order.
    let mut evidence: HashMap<&str, Vec<(usize, usize)>> = HashMap::new();
    for (pos, (prefix, named)) in parsed.iter().enumerate() {
        if let Some(p) = prefix {
            evidence.entry(p).or_default().extend(named.iter().map(|c| (pos, *c)));
        }
    }

    let from_prefix = |pos: usize, p: &str| -> Option<usize> {
        if REGIONS.contains(&p) {
            return None;
        }
        let seen = evidence.get(p).map(Vec::as_slice).unwrap_or_default();
        let mut distinct: Vec<usize> = seen.iter().map(|(_, c)| *c).collect();
        distinct.sort_unstable();
        distinct.dedup();
        if distinct.len() > MAX_PREFIX_COUNTRIES {
            return None;
        }
        // Providers keep a country's categories together, so the closest one above is the best
        // guide when a prefix is shared (`IR| IRELAND`, `IR| LOI PPV`, ..., `IR| IRAN`).
        let sibling = seen.iter().rev().find(|(at, _)| *at < pos).or(seen.first());
        sibling
            .map(|(_, c)| *c)
            .or_else(|| (!NOT_ISO.contains(&p)).then(|| tables().codes.get(p).copied()).flatten())
    };

    titles
        .iter()
        .zip(&parsed)
        .enumerate()
        .map(|(pos, (title, (prefix, named)))| {
            if let Some(c) = flag(title) {
                return vec![c];
            }
            let prefix = prefix.as_deref();
            if let Some(c) = prefix.filter(|p| STRONG.contains(p)).and_then(|p| tables().codes.get(p)) {
                return vec![*c];
            }
            if !named.is_empty() {
                return named.clone();
            }
            prefix.filter(|p| !is_abbreviation(p, title)).and_then(|p| from_prefix(pos, p)).into_iter().collect()
        })
        .collect()
}

/// Group categories by country, sorted by country name. Categories keep their order. Empty
/// categories help to explain prefixes but are not listed.
pub fn group_by_country(categories: Vec<Category>) -> Vec<Country> {
    let titles: Vec<&str> = categories.iter().map(|c| c.name.as_str()).collect();
    let classes = classify(&titles);
    let mut groups: BTreeMap<&str, (usize, Vec<Category>)> = BTreeMap::new();
    for (category, countries) in categories.into_iter().zip(classes) {
        if category.channel_count == 0 {
            continue;
        }
        for c in countries {
            groups.entry(COUNTRIES[c].1).or_insert_with(|| (c, Vec::new())).1.push(category.clone());
        }
    }
    groups
        .into_values()
        .map(|(i, categories)| {
            let (code, name, prefixes, aliases) = COUNTRIES[i];
            let search_text = normalize(&format!("{name} {code} {prefixes} {aliases}"));
            Country { code: code.into(), name: name.into(), search_text, categories }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::ContentKind;

    fn codes(titles: &[&str]) -> Vec<String> {
        classify(titles)
            .iter()
            .map(|cs| cs.iter().map(|c| COUNTRIES[*c].0).collect::<Vec<_>>().join("+"))
            .collect()
    }

    #[test]
    fn tables_are_consistent() {
        let mut seen: HashMap<String, &str> = HashMap::new();
        for (code, name, prefixes, aliases) in COUNTRIES {
            for p in std::iter::once(code.to_lowercase()).chain(prefixes.split(',').map(str::to_owned)) {
                assert!(seen.insert(p.clone(), name).is_none(), "{p} is used twice");
            }
            for a in aliases.split(',').filter(|a| !a.is_empty()) {
                assert_eq!(normalize(a), a);
            }
            for n in aliases.split(',').chain([*name]) {
                assert!(normalize(n).split(' ').count() <= MAX_PHRASE_WORDS, "{n} is too long to match");
            }
        }
        assert!(STRONG.iter().all(|s| tables().codes.contains_key(*s)));
    }

    #[test]
    fn prefixes_and_names() {
        assert_eq!(codes(&["UK| SPORTS", "NORWAY ᴳᴼᴸᴰ ᴿᴬᵂ", "|SE| FILM", "[DE] KINO", "DK: SPORT", "PL - VIP"]), [
            "GB", "NO", "SE", "DE", "DK", "PL"
        ]);
        assert_eq!(codes(&["SWEDEN HD & HEVC", "SWEDEN C MORE EVENT", "NORWAY VIAPLAY PPV ˢᵘᵖᵉʳ"]), ["SE", "SE", "NO"]);
        assert_eq!(codes(&["🇫🇮 Urheilu", "NOR| NRK", "TÜRKİYE SPOR", "ES| TDT ESPAÑA VIP"]), ["FI", "NO", "TR", "ES"]);
        assert_eq!(codes(&["24/7 DRAMA VIP", "AL-MAJD GROUP", "20:00 Match", "4K UHD 3840P", ""]), ["", "", "", "", ""]);
    }

    #[test]
    fn well_known_prefixes_beat_names() {
        assert_eq!(codes(&["US| GEORGIA PBS", "GE| GEORGIA", "NEW MEXICO LOCALS"]), ["US", "GE", ""]);
    }

    #[test]
    fn siblings_explain_non_iso_prefixes() {
        assert_eq!(codes(&["IS| YES BOXES", "IS| ISRAEL HD", "SK| SOUTH KOREA", "SK| COUPANG PPV"]), [
            "IL", "IL", "KR", "KR"
        ]);
        // Without such a sibling the ISO code applies.
        assert_eq!(codes(&["SK| MARKIZA", "IS| RUV"]), ["SK", "IS"]);
        assert_eq!(codes(&["IR| IRELAND", "IR| LOI PPV", "IR| IRAN", "IR| MOVIES 24/7"]), ["IE", "IE", "IR", "IR"]);
        assert_eq!(codes(&["CH| SWITZERLAND", "CH| DAZN PPV", "CH| CHINA / HONGKONG"]), ["CH", "CH", "CN+HK"]);
    }

    #[test]
    fn abbreviations_are_not_countries() {
        assert_eq!(codes(&["HR| CROATIA", "HR| HORSE RACING", "HR| SPORT"]), ["HR", "", "HR"]);
    }

    #[test]
    fn regions_only_count_named_countries() {
        assert_eq!(codes(&["AR| EGYPT", "AR| IRAQ", "AR| SYRIA", "AR| QATAR", "AR| KIDS"]), ["EG", "IQ", "SY", "QA", ""]);
        assert_eq!(codes(&["AR| KIDS"]), [""]);
        assert_eq!(codes(&["CRB| HAITI", "CRB| AMP", "LAT| R. DOMINICANA", "ASIA | 24/7 TAMIL"]), ["HT", "", "DO", "IN"]);
    }

    #[test]
    fn grouping_sorts_countries_and_hides_empty_categories() {
        let cat = |id: &str, name: &str, count| Category {
            id: id.into(),
            name: name.into(),
            kind: ContentKind::Live,
            channel_count: count,
        };
        let countries = group_by_country(vec![
            cat("1", "UK| SPORTS", 3),
            cat("2", "SWEDEN SPORT", 0),
            cat("3", "ALBANIA", 1),
            cat("4", "UK| NEWS", 2),
            cat("5", "MUSIC", 9),
        ]);
        assert_eq!(countries.iter().map(|c| c.name.as_str()).collect::<Vec<_>>(), ["Albania", "United Kingdom"]);
        assert_eq!(countries[1].categories.iter().map(|c| c.id.as_str()).collect::<Vec<_>>(), ["1", "4"]);
        assert!(countries[1].search_text.contains("england"));
    }
}
