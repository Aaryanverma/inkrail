//! Native preview core for Inkrail's Windows and Linux desks.
mod ffi;
mod letter_files;
mod pdf;
mod storage;

use anyhow::{bail, ensure, Context, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{ffi::CString, path::Path};

#[derive(Deserialize)]
struct Request {
    id: u64,
    token: String,
    op: String,
    args: Value,
}

impl Request {
    fn authenticated(token: &str, packet: &str) -> Option<Self> {
        let request: Self = serde_json::from_str(packet).ok()?;
        (request.token == token && !token.is_empty() && request.id < (1 << 53)).then_some(request)
    }

    fn dialog(&self) -> Result<(i32, Option<String>)> {
        match self.op.as_str() {
            "windowAction" => Ok((
                10,
                Some(self.args.as_str().context("Missing window action.")?.into()),
            )),
            "revealStorage" => Ok((11, None)),
            "beginPdfExport" => Ok((12, None)),
            op => letter_files::dialog(op, &self.args).map_err(anyhow::Error::msg),
        }
    }
}

// Values shared with InkrailAction in inkrail_core.h.
#[repr(i32)]
#[derive(PartialEq, Debug, Copy, Clone)]
enum Action {
    None,
    Ready,
    Closed,
    CloseFailed,
    PdfBegin,
    Print,
    PdfEnd,
    PdfAbort,
}

struct InkrailCore {
    token: CString,
    library: storage::Library,
    pdf_active: bool,
    print: Option<pdf::PrintJob>,
}

impl InkrailCore {
    fn new(profile: &Path) -> Result<Self> {
        let mut random = [0; 32];
        getrandom::fill(&mut random).map_err(|e| anyhow::anyhow!("{e}"))?;
        let token: String = random.iter().map(|byte| format!("{byte:02X}")).collect();
        Ok(Self {
            token: CString::new(token)?,
            library: storage::Library::new(profile)?,
            pdf_active: false,
            print: None,
        })
    }

    fn handle(&mut self, req: &Request, selection: Option<&str>) -> Result<(Action, Value)> {
        let args = &req.args;
        let mut action = Action::None;
        let value = match req.op.as_str() {
            "windowDirty" => Value::Null,
            "windowReady" => {
                action = Action::Ready;
                Value::Null
            }
            "windowClosed" => {
                action = Action::Closed;
                Value::Null
            }
            "windowCloseFailed" => {
                action = Action::CloseFailed;
                Value::Null
            }
            "windowAction" => {
                let flags: u32 = selection.context("Missing window state.")?.parse()?;
                json!({"maximized":flags & 1 != 0,"fullscreen":flags & 2 != 0})
            }
            "revealStorage" => {
                ensure!(selection == Some("1"), "Could not open the library folder.");
                Value::Null
            }
            "appInfo" => json!({"version":env!("CARGO_PKG_VERSION"), "store":false}),
            "import" | "export" | "exportInteractive" => {
                req.dialog()?;
                letter_files::dispatch(&req.op, args, selection.map(Path::new))
                    .map_err(anyhow::Error::msg)?
            }
            "beginPdfExport" => {
                let granted = !self.pdf_active && selection == Some("1");
                if granted {
                    self.pdf_active = true;
                    action = Action::PdfBegin;
                }
                Value::Bool(granted)
            }
            "exportPDF" => {
                ensure!(
                    self.pdf_active && self.print.is_none(),
                    "PDF export is unavailable."
                );
                let Some(path) = selection else {
                    return Ok((action, Value::Bool(false)));
                };
                self.print = Some(pdf::PrintJob::new(req.id, args, Path::new(path))?);
                return Ok((Action::Print, Value::Null));
            }
            "endPdfExport" => {
                ensure!(self.print.is_none(), "The letter is still printing.");
                self.pdf_active = false;
                action = if args == true {
                    Action::PdfEnd
                } else {
                    Action::PdfAbort
                };
                Value::Null
            }
            "changeStorage" | "locateStorage" => {
                bail!("This preview uses a separate library beside the executable.")
            }
            "checkForUpdates" | "openReleases" | "rateAndReview" => {
                bail!("Updates and Store reviews are unavailable in this preview.")
            }
            op => self.library.dispatch(op, args)?,
        };
        Ok((action, value))
    }
}
