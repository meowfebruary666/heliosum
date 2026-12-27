mod address;
mod package;
use address::{resolve, web_url};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};

#[cfg(test)]
mod tests;

#[derive(Clone, Default, Serialize, Deserialize)]
struct Page {
    url: String,
    title: String,
}

#[derive(Clone, Serialize, Deserialize)]
struct Tab {
    id: u64,
    private: bool,
    #[serde(flatten)]
    page: Page,
}

#[derive(Clone, Serialize, Deserialize)]
struct Browser {
    tabs: Vec<Tab>,
    active: u64,
    next: u64,
    history: Vec<Page>,
    bookmarks: Vec<Page>,
    engine: String,
    blocker: bool,
    focus: bool,
    contrast: bool,
    #[serde(default)]
    ublock: bool,
}
impl Default for Browser {
    fn default() -> Self {
        let mut b = Self {
            tabs: vec![],
            active: 0,
            next: 1,
            history: vec![],
            bookmarks: vec![],
            engine: "DuckDuckGo".into(),
            blocker: true,
            focus: false,
            contrast: false,
            ublock: false,
        };
        b.new_tab(false);
        b
    }
}
#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
enum Command {
    New { private: bool },
    Close { id: u64 },
    Select { id: u64 },
    Go { text: String },
    Visit { id: u64, url: String, title: String },
    Bookmark,
    Remove { url: String },
    ClearHistory,
    Engine { name: String },
    Toggle { name: String },
    ClosePrivate,
    ResetTabs,
}
/// Work on files, apart from the browser's state.
#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
enum Task {
    Adapt { path: String },
}

fn remember(list: &mut Vec<Page>, page: Page) {
    list.retain(|p| p.url != page.url);
    list.insert(0, page);
}

impl Browser {
    fn new_tab(&mut self, private: bool) {
        self.active = self.next;
        self.next += 1;
        self.tabs.push(Tab {
            id: self.active,
            private,
            page: Page::default(),
        });
    }
    fn repair(&mut self) {
        if !self.tabs.iter().any(|t| t.id == self.active) {
            if let Some(t) = self.tabs.last() {
                self.active = t.id;
            } else {
                self.new_tab(false);
            }
        }
    }
    fn persistent(&self) -> Self {
        let mut b = self.clone();
        b.tabs.retain(|t| !t.private);
        b.repair();
        b
    }
    fn apply(&mut self, command: Command) -> Result<Option<String>, &'static str> {
        match command {
            Command::New { private } => self.new_tab(private),
            Command::Close { id } => {
                let i = self
                    .tabs
                    .iter()
                    .position(|t| t.id == id)
                    .ok_or("Missing tab")?;
                let old = self.tabs.remove(i);
                if self.active == id {
                    if let Some(next) = self.tabs.iter().rev().find(|t| t.private == old.private) {
                        self.active = next.id;
                    }
                }
                self.repair();
            }
            Command::ResetTabs => {
                self.tabs.clear();
                self.history.clear();
                self.new_tab(false);
            }
            Command::ClosePrivate => {
                self.tabs.retain(|t| !t.private);
                self.repair();
            }
            Command::Select { id } => {
                if self.tabs.iter().any(|t| t.id == id) {
                    self.active = id;
                }
            }
            Command::Go { text } => return resolve(&text, &self.engine).map(Some),
            Command::Visit { id, url, title } => {
                if let Some(tab) = self.tabs.iter_mut().find(|t| t.id == id) {
                    let Some(parsed) = web_url(&url) else {
                        return Ok(None);
                    };
                    let page = Page {
                        url: parsed.into(),
                        title: title.chars().take(200).collect(),
                    };
                    tab.page = page.clone();
                    if !tab.private {
                        remember(&mut self.history, page);
                        self.history.truncate(250);
                    }
                }
            }
            Command::Bookmark => {
                if let Some(tab) = self
                    .tabs
                    .iter()
                    .find(|t| t.id == self.active && !t.private && !t.page.url.is_empty())
                {
                    remember(&mut self.bookmarks, tab.page.clone());
                }
            }
            Command::Remove { url } => self.bookmarks.retain(|p| p.url != url),
            Command::ClearHistory => self.history.clear(),
            Command::Engine { name }
                if matches!(name.as_str(), "DuckDuckGo" | "Google" | "Brave") =>
            {
                self.engine = name
            }
            Command::Toggle { name } => match name.as_str() {
                "blocker" => self.blocker = !self.blocker,
                "ublock" => self.ublock = !self.ublock,
                "focus" => self.focus = !self.focus,
                "contrast" => self.contrast = !self.contrast,
                _ => return Err("Unknown extension"),
            },
            _ => return Err("Unsupported command"),
        }
        Ok(None)
    }
}

fn dispatch(state: &str, request: &str) -> Result<Value, &'static str> {
    if let Ok(Task::Adapt { path }) = serde_json::from_str(request) {
        return Ok(json!({"adapted": package::adapt(&path)?}));
    }
    let mut b: Browser = if state.is_empty() {
        Browser::default()
    } else {
        serde_json::from_str(state).map_err(|_| "Unreadable session")?
    };
    let load = if request.is_empty() {
        let mut ids = std::collections::HashSet::new();
        if b.next == 0
            || b.next == u64::MAX
            || b.tabs.iter().any(|t| {
                t.id == 0
                    || t.id >= b.next
                    || !ids.insert(t.id)
                    || (!t.page.url.is_empty() && web_url(&t.page.url).is_none())
            })
        {
            return Err("Invalid saved tabs");
        }
        b = b.persistent();
        None
    } else {
        b.apply(serde_json::from_str(request).map_err(|_| "Invalid command")?)?
    };
    if let Some(url) = load {
        return Ok(json!({"load":url}));
    }
    Ok(json!({"state":b,"disk":b.persistent()}))
}

/// # Safety
/// Both pointers must reference valid NUL-terminated strings until return.
/// The caller owns the result and must release it once with helium_free.
#[no_mangle]
pub unsafe extern "C" fn helium_run(state: *const c_char, request: *const c_char) -> *mut c_char {
    let response = std::panic::catch_unwind(|| {
        let state = unsafe { CStr::from_ptr(state) }
            .to_str()
            .map_err(|_| "Invalid state")?;
        let command = unsafe { CStr::from_ptr(request) }
            .to_str()
            .map_err(|_| "Invalid request")?;
        dispatch(state, command)
    })
    .unwrap_or(Err("Browser core error"))
    .unwrap_or_else(|error| json!({"error":error}));
    CString::new(response.to_string()).unwrap().into_raw()
}

/// # Safety
/// Pass only a live result of helium_run, exactly once.
#[no_mangle]
pub unsafe extern "C" fn helium_free(ptr: *mut c_char) {
    drop(unsafe { CString::from_raw(ptr) });
}
