use serde_json::{json, Value};
use std::fs::{rename, File};
use std::io::{Read, Write};
use zip::{write::SimpleFileOptions, CompressionMethod, ZipArchive, ZipWriter};

/// iOS refuses extensions whose background page always runs, which is what older extensions ask for
/// unless they say otherwise. Rewrites the manifest of such a package so that the page runs when needed.
/// Returns whether anything was changed.
pub fn adapt(path: &str) -> Result<bool, &'static str> {
    const BAD: &str = "This extension package is damaged";
    let mut source = ZipArchive::new(File::open(path).map_err(|_| BAD)?).map_err(|_| BAD)?;
    let mut text = String::new();
    source
        .by_name("manifest.json")
        .map_err(|_| "This file is not an extension")?
        .take(4 << 20)
        .read_to_string(&mut text)
        .map_err(|_| BAD)?;
    // WebKit reports manifests that do not parse better than this could.
    let Ok(mut manifest) = serde_json::from_str::<Value>(text.trim_start_matches('\u{feff}'))
    else {
        return Ok(false);
    };
    let old = manifest["manifest_version"] == 2;
    let Some(background) = manifest
        .get_mut("background")
        .and_then(Value::as_object_mut)
    else {
        return Ok(false);
    };
    let persistent = background.get("persistent").and_then(Value::as_bool);
    if persistent == Some(false) || (persistent.is_none() && !old) {
        return Ok(false);
    }
    background.insert("persistent".into(), json!(false));

    let draft = format!("{path}.new");
    let mut write = || -> zip::result::ZipResult<()> {
        let mut target = ZipWriter::new(File::create(&draft)?);
        for index in 0..source.len() {
            let entry = source.by_index_raw(index)?;
            if entry.name() != "manifest.json" {
                target.raw_copy_file(entry)?;
            }
        }
        let plain = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
        target.start_file("manifest.json", plain)?;
        target.write_all(manifest.to_string().as_bytes())?;
        target.finish()?;
        Ok(rename(&draft, path)?)
    };
    write().map(|_| true).map_err(|_| {
        let _ = std::fs::remove_file(&draft);
        BAD
    })
}
