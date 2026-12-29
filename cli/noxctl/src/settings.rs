use crate::{print_json, CliError, Client};
use clap::Subcommand;
use noxflow_config::{default_setting, default_settings, validate_setting, validate_settings_map};
use noxflow_ipc::{Request, Response};
use serde_json::{json, Value};
use std::collections::BTreeMap;

#[derive(Subcommand, Debug)]
pub(crate) enum SettingsCommand {
    /// Read one typed runtime setting.
    Get { key: String },
    /// Set one typed runtime setting (JSON literal, or a raw string for string settings).
    Set { key: String, value: String },
    /// List every typed runtime setting.
    List,
    /// Reset one setting or every setting to schema defaults.
    Reset { key: Option<String> },
    /// Print the JSON Schema for typed runtime settings.
    Schema,
    /// Validate the daemon settings map or a single key/value pair.
    Validate {
        key: Option<String>,
        value: Option<String>,
    },
}

pub(crate) fn run(client: &Client, json: bool, command: SettingsCommand) -> Result<(), CliError> {
    match command {
        SettingsCommand::Get { key } => get(client, json, &key),
        SettingsCommand::Set { key, value } => set(client, json, &key, &value),
        SettingsCommand::List => list(client, json),
        SettingsCommand::Reset { key } => reset(client, json, key.as_deref()),
        SettingsCommand::Schema => {
            println!("{}", noxflow_config::settings_schema_json());
            Ok(())
        }
        SettingsCommand::Validate { key, value } => validate(client, json, key, value),
    }
}

fn render_value(value: &Value) -> String {
    match value {
        Value::String(text) => text.clone(),
        other => serde_json::to_string(other).unwrap_or_else(|_| "null".into()),
    }
}

fn get(client: &Client, json: bool, key: &str) -> Result<(), CliError> {
    let response = client.request(
        Request::GetSetting {
            key: key.to_owned(),
        },
        "settings-get",
    )?;
    let Response::Setting(setting) = response else {
        return Err(CliError::Protocol(
            "daemon returned an unexpected response to get_setting".into(),
        ));
    };
    if json {
        print_json(&json!({"key": setting.key, "value": setting.value}));
    } else {
        println!("{}", render_value(&setting.value));
    }
    Ok(())
}

fn parse_value(key: &str, raw: &str) -> Result<Value, CliError> {
    let trimmed = raw.trim();
    let default = default_setting(key);
    let string_typed = matches!(default, Some(Value::String(_)));
    match serde_json::from_str::<Value>(trimmed) {
        Ok(value) if string_typed && !value.is_string() => Ok(Value::String(raw.to_owned())),
        Ok(value) => Ok(value),
        Err(_) if string_typed => Ok(Value::String(raw.to_owned())),
        Err(error) => Err(CliError::Usage(format!(
            "invalid JSON value for {key}: {error}"
        ))),
    }
}

fn set(client: &Client, json: bool, key: &str, raw: &str) -> Result<(), CliError> {
    let value = parse_value(key, raw)?;
    let response = client.request(
        Request::SetSetting {
            key: key.to_owned(),
            value: value.clone(),
        },
        "settings-set",
    )?;
    let Response::SettingUpdated(updated) = response else {
        return Err(CliError::Protocol(
            "daemon returned an unexpected response to set_setting".into(),
        ));
    };
    if json {
        print_json(&json!({"key": updated.key, "value": updated.value}));
    } else {
        println!("{} = {}", updated.key, render_value(&updated.value));
    }
    Ok(())
}

fn read_settings(client: &Client) -> Result<BTreeMap<String, Value>, CliError> {
    let response = client.request(Request::GetSettings, "settings-list")?;
    let Response::Settings(map) = response else {
        return Err(CliError::Protocol(
            "daemon returned an unexpected response to get_settings".into(),
        ));
    };
    Ok(map.settings)
}

fn list(client: &Client, json: bool) -> Result<(), CliError> {
    let settings = read_settings(client)?;
    if json {
        print_json(&Value::Object(settings.into_iter().collect()));
    } else {
        for (key, value) in settings {
            println!("{key} = {}", render_value(&value));
        }
    }
    Ok(())
}

fn reset(client: &Client, json: bool, key: Option<&str>) -> Result<(), CliError> {
    let mut target = BTreeMap::new();
    if let Some(key) = key {
        let default = default_setting(key)
            .ok_or_else(|| CliError::Usage(format!("unknown setting key: {key}")))?;
        target.insert(key.to_owned(), default);
    } else {
        target = default_settings();
    }

    let current = read_settings(client)?;
    for (key, default) in &target {
        if current.get(key) != Some(default) {
            let response = client.request(
                Request::SetSetting {
                    key: key.clone(),
                    value: default.clone(),
                },
                "settings-reset",
            )?;
            if !matches!(response, Response::SettingUpdated(_)) {
                return Err(CliError::Protocol(
                    "daemon returned an unexpected response to set_setting".into(),
                ));
            }
        }
    }
    if json {
        print_json(&Value::Object(target.into_iter().collect()));
    } else {
        for (key, value) in target {
            println!("{key} = {}", render_value(&value));
        }
    }
    Ok(())
}

fn validate(
    client: &Client,
    json: bool,
    key: Option<String>,
    value: Option<String>,
) -> Result<(), CliError> {
    match (key, value) {
        (Some(key), Some(raw)) => {
            let parsed = parse_value(&key, &raw)?;
            if let Err(message) = validate_setting(&key, &parsed) {
                return Err(CliError::Local(message));
            }
        }
        (Some(_), None) => {
            return Err(CliError::Usage(
                "settings validate requires KEY and VALUE, or neither".into(),
            ))
        }
        (None, Some(_)) => {
            return Err(CliError::Usage(
                "settings validate requires KEY and VALUE, or neither".into(),
            ))
        }
        (None, None) => {
            let settings = read_settings(client)?;
            if let Err(errors) = validate_settings_map(&settings) {
                return Err(CliError::Local(
                    errors
                        .into_iter()
                        .map(|error| error.to_string())
                        .collect::<Vec<_>>()
                        .join("; "),
                ));
            }
        }
    }
    if json {
        print_json(&json!({"valid": true}));
    } else {
        println!("ok");
    }
    Ok(())
}
