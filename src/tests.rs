use super::*;
#[test]
fn private_isolation_and_restore() {
    let mut b = Browser::default();
    b.apply(Command::Visit {
        id: 1,
        url: "https://public.test".into(),
        title: "Home".into(),
    })
    .unwrap();
    b.new_tab(true);
    b.apply(Command::Visit {
        id: 2,
        url: "https://secret.test".into(),
        title: "Secret".into(),
    })
    .unwrap();
    b.apply(Command::Bookmark).unwrap();
    let disk = serde_json::to_string(&b.persistent()).unwrap();
    assert!(!disk.contains("secret"));
    let restored = dispatch(&disk, "").unwrap();
    assert_eq!(restored["state"]["active"], 1);
    assert_eq!(b.history.len(), 1);
    assert!(b.bookmarks.is_empty());
    b.apply(Command::ClosePrivate).unwrap();
    assert_eq!(b.tabs.len(), 1);
}
#[test]
fn lifecycle() {
    let mut b = Browser::default();
    for _ in 0..2 {
        b.apply(Command::Visit {
            id: 1,
            url: "https://example.com".into(),
            title: "Test".into(),
        })
        .unwrap();
        b.apply(Command::Bookmark).unwrap();
    }
    assert_eq!(b.history.len(), 1);
    assert_eq!(b.bookmarks.len(), 1);
    b.apply(Command::ClearHistory).unwrap();
    b.apply(Command::Close { id: 1 }).unwrap();
    assert_eq!(b.active, 2);
    b.apply(Command::Visit {
        id: 1,
        url: "https://closed.test".into(),
        title: "".into(),
    })
    .unwrap();
    assert!(b.history.is_empty());
    assert_eq!(b.tabs.len(), 1);
    assert_eq!(b.bookmarks.len(), 1);
}
#[test]
fn abi_round_trip() {
    let state = CString::new("").unwrap();
    let request = CString::new(r#"{"op":"go","text":"!gh rust"}"#).unwrap();
    unsafe {
        let p = helium_run(state.as_ptr(), request.as_ptr());
        let reply: Value = serde_json::from_slice(CStr::from_ptr(p).to_bytes()).unwrap();
        helium_free(p);
        assert_eq!(reply["load"], "https://github.com/search?q=rust");
    }
}

#[test]
fn swift_command_contract() {
    let mut reply = dispatch("", "").unwrap();
    let commands = [
        json!({"op":"engine","name":"Brave"}),
        json!({"op":"toggle","name":"focus"}),
        json!({"op":"toggle","name":"ublock"}),
        json!({"op":"visit","id":1,"url":"https://example.com/","title":"Sample"}),
        json!({"op":"bookmark"}),
        json!({"op":"new","private":true}),
        json!({"op":"visit","id":2,"url":"https://hidden.test/","title":"Secret"}),
        json!({"op":"select","id":1}),
        json!({"op":"closePrivate"}),
        json!({"op":"clearHistory"}),
        json!({"op":"resetTabs"}),
    ];
    for command in commands {
        reply = dispatch(&reply["state"].to_string(), &command.to_string()).unwrap();
        assert!(!reply["disk"].to_string().contains("hidden.test"));
    }
    assert_eq!(reply["disk"]["tabs"].as_array().unwrap().len(), 1);
    assert_eq!(reply["disk"]["tabs"][0]["url"], "");
    assert_eq!(reply["disk"]["bookmarks"][0]["title"], "Sample");
    assert_eq!(reply["disk"]["history"], json!([]));
    assert_eq!(reply["disk"]["focus"], true);
    assert_eq!(reply["disk"]["ublock"], true);
    assert_eq!(reply["disk"]["engine"], "Brave");
}

#[test]
fn bundled_resources_are_valid() {
    let rules: Value = serde_json::from_str(include_str!("../App/Block.json")).unwrap();
    assert_eq!(rules.as_array().unwrap().len(), 13);
    for rule in rules.as_array().unwrap() {
        assert_eq!(rule["action"]["type"], "block");
        assert_eq!(rule["trigger"]["load-type"], json!(["third-party"]));
    }
    for raw in [
        include_str!("../App/Extensions/Focus/manifest.json"),
        include_str!("../App/Extensions/Contrast/manifest.json"),
    ] {
        let addon: Value = serde_json::from_str(raw).unwrap();
        assert_eq!(addon["manifest_version"], 3);
        assert!(addon.get("permissions").is_none());
        assert_eq!(addon["content_scripts"][0]["css"], json!(["style.css"]));
        assert!(addon["content_scripts"][0].get("js").is_none());
    }
}

#[test]
fn restore_rejects_bad_tabs_and_migrates_settings() {
    let mut state = dispatch("", "").unwrap()["disk"].clone();
    state.as_object_mut().unwrap().remove("ublock");
    assert_eq!(
        dispatch(&state.to_string(), "").unwrap()["state"]["ublock"],
        false
    );
    state["tabs"][0]["url"] = json!("file:///etc");
    assert!(dispatch(&state.to_string(), "").is_err());
    state["tabs"][0]["url"] = json!("");
    state["next"] = json!(1);
    assert!(dispatch(&state.to_string(), "").is_err());
}
