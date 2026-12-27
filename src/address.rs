use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
use std::{collections::HashMap, sync::LazyLock};
use url::Url;

static BANGS: LazyLock<HashMap<String, String>> = LazyLock::new(|| {
    serde_json::from_str(include_str!("bangs.json")).expect("invalid shortcut catalog")
});

pub fn web_url(input: &str) -> Option<Url> {
    let url = Url::parse(input).ok()?;
    (matches!(url.scheme(), "http" | "https")
        && url.has_host()
        && url.username().is_empty()
        && url.password().is_none())
    .then_some(url)
}

pub fn resolve(input: &str, engine: &str) -> Result<String, &'static str> {
    let text = input.trim();
    if text.is_empty() || text.len() > 16384 {
        return Err("Enter a shorter address or search.");
    }
    let lower = text.to_ascii_lowercase();
    if lower.starts_with("https:") || lower.starts_with("http:") {
        return web_url(text).map(Into::into).ok_or("Invalid web address.");
    }
    let encode = |q: &str| utf8_percent_encode(q, NON_ALPHANUMERIC).to_string();
    if let Some(bang) = text.strip_prefix('!') {
        let mut parts = bang.splitn(2, char::is_whitespace);
        if let Some(template) = BANGS.get(&parts.next().unwrap_or_default().to_lowercase()) {
            let query = parts.next().unwrap_or_default().trim();
            let url = web_url(&template.replace("{searchTerms}", &encode(query)))
                .ok_or("Invalid shortcut.")?;
            if query.is_empty() && template.contains("{searchTerms}") {
                return Ok(format!("{}/", url.origin().ascii_serialization()));
            }
            return Ok(url.into());
        }
    }
    if text.split_once("://").is_some_and(|(prefix, _)| {
        prefix
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'))
    }) || ["javascript:", "data:", "file:", "blob:"]
        .iter()
        .any(|s| lower.starts_with(s))
    {
        return Err("Only HTTP and HTTPS addresses are supported.");
    }
    let authority = text.split(['/', '?', '#']).next().unwrap_or_default();
    if !authority.contains(char::is_whitespace)
        && (authority.contains('.')
            || authority.starts_with('[')
            || authority.split(':').next() == Some("localhost"))
    {
        return web_url(&format!("https://{text}"))
            .map(Into::into)
            .ok_or("Invalid web address.");
    }
    let base = match engine {
        "Google" => "https://www.google.com/search?q=",
        "Brave" => "https://search.brave.com/search?q=",
        _ => "https://duckduckgo.com/?q=",
    };
    Ok(format!("{base}{}", encode(text)))
}

#[test]
fn shortcuts_and_addresses() {
    assert!(BANGS.len() > 12000);
    assert!(BANGS.values().all(|u| web_url(u).is_some()));
    assert_eq!(
        resolve("!GH a&b +", "").unwrap(),
        "https://github.com/search?q=a%26b%20%2B"
    );
    assert_eq!(
        resolve("example.org/?link=https://example.com", "").unwrap(),
        "https://example.org/?link=https://example.com"
    );
    assert_eq!(resolve("!wiki", "").unwrap(), "https://wikipedia.org/");
    assert_eq!(
        resolve("example.org:8080/a b", "").unwrap(),
        "https://example.org:8080/a%20b"
    );
    assert!(resolve("a simple search", "Brave")
        .unwrap()
        .contains("brave.com/search?q=a%20simple%20search"));
    for bad in [
        "javascript:alert(1)",
        "file:///etc",
        "https://site.test@evil.test",
        "data:text/html,test",
    ] {
        assert!(resolve(bad, "").is_err());
    }
}
