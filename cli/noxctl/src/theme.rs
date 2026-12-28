use crate::{cache_home, config_home, print_json, Client, CliError};
use clap::{Subcommand, ValueEnum};
use noxflow_ipc::{Request, Response};
use serde_json::{json, Value};
use std::ffi::OsString;
use std::fs;
use std::path::PathBuf;
use std::process::Command;

#[derive(Subcommand, Debug)]
pub(crate) enum ThemeCommand {
    /// Regenerate the palette and fan it out to every desktop target.
    Apply {
        /// Wallpaper image or video path (defaults to the current wallpaper).
        wallpaper: Option<PathBuf>,
        /// Regenerate even when the palette is locked.
        #[arg(long)]
        force: bool,
    },
    /// Show the currently cached palette without applying it.
    Preview,
    /// Select the Material-3 scheme variant.
    Variant { variant: ThemeVariantArg },
    /// Select the colour mode.
    Mode { mode: ThemeModeArg },
    /// Lock or unlock the current palette.
    Lock {
        #[arg(value_enum)]
        state: Option<LockState>,
        /// Remove the palette lock.
        #[arg(long)]
        unlock: bool,
    },
}

#[derive(Clone, Copy, Debug, ValueEnum)]
pub(crate) enum ThemeVariantArg {
    #[value(name = "tonal-spot")]
    TonalSpot,
    Vibrant,
    Fidelity,
    Monochrome,
}

impl ThemeVariantArg {
    fn as_str(self) -> &'static str {
        match self {
            Self::TonalSpot => "tonal-spot",
            Self::Vibrant => "vibrant",
            Self::Fidelity => "fidelity",
            Self::Monochrome => "monochrome",
        }
    }
}

#[derive(Clone, Copy, Debug, ValueEnum)]
pub(crate) enum ThemeModeArg {
    Dark,
    Light,
    Oled,
    Auto,
}

impl ThemeModeArg {
    fn as_str(self) -> &'static str {
        match self {
            Self::Dark => "dark",
            Self::Light => "light",
            Self::Oled => "oled",
            Self::Auto => "auto",
        }
    }
}

#[derive(Clone, Copy, Debug, ValueEnum)]
pub(crate) enum LockState {
    #[value(alias = "true")]
    On,
    #[value(alias = "false")]
    Off,
}

fn sync_script() -> PathBuf {
    if let Some(path) = std::env::var_os("NOXFLOW_THEME_SYNC") {
        return PathBuf::from(path);
    }
    config_home().join("hypr/scripts/theme-sync.sh")
}

fn run_sync(args: &[OsString]) -> Result<std::process::Output, CliError> {
    let script = sync_script();
    if !script.is_file() {
        return Err(CliError::Local(format!(
            "theme-sync.sh unavailable at {}",
            script.display()
        )));
    }
    Command::new(&script)
        .args(args)
        .stdin(std::process::Stdio::null())
        .output()
        .map_err(|error| CliError::Local(format!("unable to run theme-sync.sh: {error}")))
}

fn output_summary(output: &std::process::Output) -> Value {
    json!({
        "exitCode": output.status.code(),
        "stdout": String::from_utf8_lossy(&output.stdout).trim_end(),
        "stderr": String::from_utf8_lossy(&output.stderr).trim_end(),
    })
}

fn print_sync_output(output: &std::process::Output) {
    if !output.stdout.is_empty() {
        print!("{}", String::from_utf8_lossy(&output.stdout));
    }
    if !output.stderr.is_empty() {
        eprint!("{}", String::from_utf8_lossy(&output.stderr));
    }
}

fn sync_error(output: &std::process::Output) -> CliError {
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_owned();
    let message = if stderr.is_empty() {
        format!("theme-sync.sh failed with {}", output.status)
    } else {
        format!("theme-sync.sh failed: {stderr}")
    };
    CliError::Local(message)
}

fn set_setting(client: &Client, key: &str, value: Value, id: &str) -> Result<Value, CliError> {
    let response = client.request(
        Request::SetSetting {
            key: key.to_owned(),
            value,
        },
        id,
    )?;
    match response {
        Response::SettingUpdated(updated) => Ok(json!({"key": updated.key, "value": updated.value})),
        _ => Err(CliError::Protocol(format!(
            "daemon returned an unexpected response to {id}"
        ))),
    }
}

fn sync_if_available(args: &[OsString]) -> Result<(bool, Option<Value>), CliError> {
    if !sync_script().is_file() {
        return Ok((false, None));
    }
    let output = run_sync(args)?;
    if !output.status.success() {
        return Err(sync_error(&output));
    }
    Ok((true, Some(output_summary(&output))))
}

pub(crate) fn run(client: &Client, json: bool, command: ThemeCommand) -> Result<(), CliError> {
    match command {
        ThemeCommand::Apply { wallpaper, force } => {
            let mut args = Vec::new();
            if let Some(wallpaper) = wallpaper {
                args.push(wallpaper.into_os_string());
            }
            if force {
                args.push(OsString::from("--force"));
            }
            let output = run_sync(&args)?;
            if !output.status.success() {
                return Err(sync_error(&output));
            }
            if json {
                let mut result = output_summary(&output);
                result["ok"] = json!(true);
                result["script"] = json!(sync_script().to_string_lossy());
                print_json(&result);
            } else {
                print_sync_output(&output);
            }
            Ok(())
        }
        ThemeCommand::Preview => preview(json),
        ThemeCommand::Variant { variant } => {
            let value = variant.as_str();
            let setting = set_setting(
                client,
                "appearance.theme_variant",
                json!(value),
                "theme-variant",
            )?;
            let (synced, output) = sync_if_available(&[
                OsString::from("--variant"),
                OsString::from(value),
            ])?;
            report_setting(json, setting, synced, output);
            Ok(())
        }
        ThemeCommand::Mode { mode } => {
            let value = mode.as_str();
            let setting = if matches!(mode, ThemeModeArg::Auto) {
                None
            } else {
                Some(set_setting(
                    client,
                    "appearance.theme_mode",
                    json!(value),
                    "theme-mode",
                )?)
            };
            let (synced, output) =
                sync_if_available(&[OsString::from("--mode"), OsString::from(value)])?;
            if let Some(setting) = setting {
                report_setting(json, setting, synced, output);
            } else if json {
                print_json(&json!({
                    "mode": value,
                    "synced": synced,
                    "sync": output,
                }));
            } else if synced {
                println!("mode = {value}");
            } else {
                println!("mode = {value} (theme-sync.sh unavailable)");
            }
            Ok(())
        }
        ThemeCommand::Lock { state, unlock } => {
            let locked = if unlock {
                false
            } else {
                !matches!(state, Some(LockState::Off))
            };
            let setting = set_setting(
                client,
                "appearance.locked_palette",
                json!(locked),
                "theme-lock",
            )?;
            let flag = if locked { "--lock" } else { "--unlock" };
            let (synced, output) = sync_if_available(&[OsString::from(flag)])?;
            report_setting(json, setting, synced, output);
            Ok(())
        }
    }
}

fn report_setting(json: bool, setting: Value, synced: bool, output: Option<Value>) {
    if json {
        print_json(&json!({
            "key": setting["key"],
            "value": setting["value"],
            "synced": synced,
            "sync": output,
        }));
    } else {
        println!("{} = {}", setting["key"], setting["value"]);
        if !synced {
            println!("theme-sync.sh unavailable; setting saved");
        } else if let Some(Value::String(stdout)) = output.as_ref().map(|value| &value["stdout"]) {
            if !stdout.is_empty() {
                println!("{stdout}");
            }
        }
    }
}

fn preview(json: bool) -> Result<(), CliError> {
    let path = cache_home().join("hypr/theme-palette.json");
    match fs::read_to_string(&path) {
        Ok(content) => {
            let palette: Value = serde_json::from_str(&content).map_err(|error| {
                CliError::Local(format!("invalid palette {}: {error}", path.display()))
            })?;
            if json {
                print_json(&json!({
                    "available": true,
                    "path": path,
                    "palette": palette,
                }));
            } else {
                println!("{}", serde_json::to_string_pretty(&palette).unwrap());
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            if json {
                print_json(&json!({
                    "available": false,
                    "path": path,
                    "palette": Value::Null,
                }));
            } else {
                println!("no cached palette at {}", path.display());
            }
        }
        Err(error) => {
            return Err(CliError::Local(format!(
                "unable to read {}: {error}",
                path.display()
            )))
        }
    }
    Ok(())
}
