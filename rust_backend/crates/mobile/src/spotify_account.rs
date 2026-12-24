//! Spotify account metadata session.
//!
//! This module is deliberately separate from SpotiFLAC's audio providers. It
//! reads account identity, liked tracks and playlist metadata; downloads and
//! playback continue to use the configured SpotiFLAC providers and player.
//!
//! Spotify's browser-facing account endpoints are not a stable public API.
//! They may change without notice; the UI must report those failures clearly.

use hmac::{Hmac, KeyInit, Mac};
use regex::Regex;
use serde_json::{Value, json};
use sha1::Sha1;
use spotiflac_network::{HttpRequest, NetworkService, NetworkSession};
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const SPOTIFY_HOME: &str = "https://open.spotify.com";
const SPOTIFY_API: &str = "https://api.spotify.com/v1";
const SPOTIFY_GRAPHQL: &str = "https://api-partner.spotify.com/pathfinder/v2/query";

// Persisted query identifiers currently used by Spotify's web player. They
// are isolated here so a protocol update has one small, testable touchpoint.
const HASH_LIBRARY_TRACKS: &str =
    "087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240";
const HASH_LIBRARY_V3: &str = "2de10199b2441d6e4ae875f27d2db361020c399fb10b03951120223fbed10b08";
const HASH_PLAYLIST: &str = "63df14979e27306db09b9f71c4c1a792440026e64c39ebc6381df43d46342807";

#[derive(Clone)]
struct AccountSession {
    sp_dc: String,
    access_token: String,
    expires_at_ms: u64,
}

struct SpotifyAccountClient {
    _network: Arc<NetworkService>,
    http: Arc<NetworkSession>,
    session: Mutex<Option<AccountSession>>,
    gql_hashes: Mutex<BTreeMap<String, String>>,
}

static CLIENT: OnceLock<Result<SpotifyAccountClient, String>> = OnceLock::new();

fn client() -> Result<&'static SpotifyAccountClient, String> {
    match CLIENT.get_or_init(|| {
        let network = NetworkService::new().map_err(|error| error.to_string())?;
        let http = network.native_session(Duration::from_secs(25));
        Ok(SpotifyAccountClient {
            _network: network,
            http,
            session: Mutex::new(None),
            gql_hashes: Mutex::new(BTreeMap::new()),
        })
    }) {
        Ok(client) => Ok(client),
        Err(error) => Err(error.clone()),
    }
}

impl SpotifyAccountClient {
    fn request(
        &self,
        method: &str,
        url: &str,
        headers: BTreeMap<String, String>,
        body: Option<String>,
    ) -> Result<String, String> {
        let response = self
            .http
            .request(
                HttpRequest {
                    url: url.to_owned(),
                    method: method.to_owned(),
                    body: body.unwrap_or_default(),
                    headers,
                    default_json: true,
                    user_agent: USER_AGENT.to_owned(),
                },
                || Ok(()),
            )
            .map_err(|error| format!("Spotify network request failed: {error}"))?;

        let response_text = String::from_utf8_lossy(&response.body).into_owned();
        if response.status == 429 {
            let retry_after = response
                .headers
                .get("Retry-After")
                .and_then(|values| values.first())
                .map(|value| value.trim())
                .filter(|value| !value.is_empty());
            return Err(match retry_after {
                Some(value) => format!(
                    "Spotify is rate-limiting account requests (HTTP 429). Retry after {value}. Your browser sign-in has been saved; wait before trying again."
                ),
                None => "Spotify is rate-limiting account requests (HTTP 429). Your browser sign-in has been saved; wait before trying again.".to_owned(),
            });
        }
        if !(200..300).contains(&response.status) {
            let detail = response_text.chars().take(500).collect::<String>();
            return Err(format!(
                "Spotify returned HTTP {} {}",
                response.status, detail
            ));
        }
        Ok(response_text)
    }

    fn get_json(&self, url: &str, headers: BTreeMap<String, String>) -> Result<Value, String> {
        let raw = self.request("GET", url, headers, None)?;
        serde_json::from_str(&raw)
            .map_err(|error| format!("Spotify returned invalid JSON: {error}"))
    }

    fn post_json(
        &self,
        url: &str,
        headers: BTreeMap<String, String>,
        body: &Value,
    ) -> Result<Value, String> {
        let raw = self.request("POST", url, headers, Some(body.to_string()))?;
        let value: Value = serde_json::from_str(&raw)
            .map_err(|error| format!("Spotify returned invalid JSON: {error}"))?;
        if let Some(errors) = value.get("errors").and_then(Value::as_array)
            && let Some(message) = errors
                .first()
                .and_then(|error| error.get("message"))
                .and_then(Value::as_str)
        {
            return Err(format!("Spotify account request failed: {message}"));
        }
        if let Some(message) = value
            .get("error")
            .and_then(|error| error.get("message"))
            .and_then(Value::as_str)
        {
            return Err(format!("Spotify account request failed: {message}"));
        }
        Ok(value)
    }

    fn web_player_bundle(&self) -> Result<(String, String), String> {
        let html = self.request(
            "GET",
            SPOTIFY_HOME,
            BTreeMap::from([("Accept".to_owned(), "text/html".to_owned())]),
            None,
        )?;
        let script = Regex::new(r#"src="([^"]*web-player/web-player\.[^"]+\.js)""#)
            .map_err(|error| error.to_string())?
            .captures(&html)
            .and_then(|capture| capture.get(1))
            .map(|capture| capture.as_str().to_owned())
            .ok_or_else(|| "Spotify's web player bundle was not found. Spotify may have changed its login page.".to_owned())?;
        let bundle_url = if script.starts_with('/') {
            format!("{SPOTIFY_HOME}{script}")
        } else {
            script
        };
        let bundle = self.request("GET", &bundle_url, BTreeMap::new(), None)?;
        Ok((bundle_url, bundle))
    }

    fn fetch_totp_secret(&self, bundle: &str) -> Result<(u32, Vec<u8>), String> {
        let patterns = [
            r#"\{secret:'((?:\\.|[^'\\])*)',version:(\d+)\}"#,
            r#"\{secret:"((?:\\.|[^"\\])*)",version:(\d+)\}"#,
        ];
        let mut best: Option<(u32, Vec<u8>)> = None;
        for pattern in patterns {
            let regex = Regex::new(pattern).map_err(|error| error.to_string())?;
            for capture in regex.captures_iter(bundle) {
                let Some(version) = capture
                    .get(2)
                    .and_then(|value| value.as_str().parse::<u32>().ok())
                else {
                    continue;
                };
                if best
                    .as_ref()
                    .is_some_and(|(current, _)| *current >= version)
                {
                    continue;
                }
                let literal = js_unescape(capture.get(1).map_or("", |value| value.as_str()));
                let transformed = literal
                    .chars()
                    .enumerate()
                    .map(|(index, character)| {
                        ((character as u32) ^ (index as u32 % 33 + 9)).to_string()
                    })
                    .collect::<String>();
                best = Some((version, transformed.into_bytes()));
            }
        }
        let (version, raw_key) = best.ok_or_else(|| {
            "Spotify's web player no longer exposes the login token parameters expected by SpotiFLAC.".to_owned()
        })?;
        Ok((version, raw_key))
    }

    fn server_time_seconds(&self) -> u64 {
        self.get_json(&format!("{SPOTIFY_HOME}/api/server-time"), BTreeMap::new())
            .ok()
            .and_then(|value| {
                value
                    .get("serverTime")
                    .or_else(|| value.get("server_time"))
                    .and_then(Value::as_u64)
            })
            .unwrap_or_else(now_seconds)
    }

    fn request_web_player_token(&self, sp_dc: &str) -> Result<(String, u64), String> {
        if sp_dc.trim().is_empty()
            || sp_dc
                .chars()
                .any(|character| matches!(character, '\r' | '\n' | ';'))
        {
            return Err("Spotify login did not return a valid session cookie.".to_owned());
        }
        let (_, bundle) = self.web_player_bundle()?;
        let (version, secret_bytes) = self.fetch_totp_secret(&bundle)?;
        let timestamp = self.server_time_seconds();
        let totp = generate_totp(&secret_bytes, timestamp)?;
        let url = format!(
            "{SPOTIFY_HOME}/api/token?reason=transport&productType=web-player&totp={totp}&totpServer={totp}&totpVer={version}"
        );
        let value = self.get_json(
            &url,
            BTreeMap::from([
                ("App-Platform".to_owned(), "WebPlayer".to_owned()),
                ("Cookie".to_owned(), format!("sp_dc={};", sp_dc.trim())),
                ("Accept".to_owned(), "application/json".to_owned()),
            ]),
        )?;
        let token = value
            .get("accessToken")
            .and_then(Value::as_str)
            .filter(|token| token.len() > 50)
            .ok_or_else(|| {
                "Spotify did not issue an account access token. Sign in again.".to_owned()
            })?;
        let expires_at_ms = value
            .get("accessTokenExpirationTimestampMs")
            .and_then(Value::as_u64)
            .or_else(|| {
                value
                    .get("expiresIn")
                    .and_then(Value::as_u64)
                    .map(|seconds| now_millis().saturating_add(seconds.saturating_mul(1000)))
            })
            .unwrap_or_else(|| now_millis().saturating_add(3_300_000));
        Ok((token.to_owned(), expires_at_ms))
    }

    fn login(&self, sp_dc: &str) -> Result<Value, String> {
        let (access_token, expires_at_ms) = self.request_web_player_token(sp_dc)?;
        let account = self.fetch_profile(&access_token)?;
        *self
            .session
            .lock()
            .map_err(|_| "Spotify session lock is unavailable".to_owned())? =
            Some(AccountSession {
                sp_dc: sp_dc.trim().to_owned(),
                access_token,
                expires_at_ms,
            });
        Ok(account)
    }

    fn fetch_profile(&self, access_token: &str) -> Result<Value, String> {
        let value = self.get_json(
            &format!("{SPOTIFY_API}/me"),
            BTreeMap::from([
                ("Authorization".to_owned(), format!("Bearer {access_token}")),
                ("Accept".to_owned(), "application/json".to_owned()),
            ]),
        )?;
        let images = value
            .get("images")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        Ok(json!({
            "id": value.get("id").and_then(Value::as_str).unwrap_or_default(),
            "display_name": value.get("display_name").and_then(Value::as_str).unwrap_or("Spotify account"),
            "image_url": images.first().and_then(|image| image.get("url")).and_then(Value::as_str).unwrap_or_default(),
            "spotify_url": value.get("external_urls").and_then(|urls| urls.get("spotify")).and_then(Value::as_str).unwrap_or_default(),
            "product": value.get("product").and_then(Value::as_str).unwrap_or_default()
        }))
    }

    fn access_token(&self) -> Result<String, String> {
        let stored = self
            .session
            .lock()
            .map_err(|_| "Spotify session lock is unavailable".to_owned())?
            .clone()
            .ok_or_else(|| "Spotify is not connected. Sign in to your account first.".to_owned())?;
        if stored.expires_at_ms > now_millis().saturating_add(60_000) {
            return Ok(stored.access_token);
        }
        let (access_token, expires_at_ms) = self.request_web_player_token(&stored.sp_dc)?;
        *self
            .session
            .lock()
            .map_err(|_| "Spotify session lock is unavailable".to_owned())? =
            Some(AccountSession {
                sp_dc: stored.sp_dc,
                access_token: access_token.clone(),
                expires_at_ms,
            });
        Ok(access_token)
    }

    fn parse_operation_hash(source: &str, operation: &str) -> Option<String> {
        let pattern = Regex::new(r#""([^"]+)","(?:query|mutation)","([a-f0-9]{64})""#).ok()?;
        pattern
            .captures_iter(source)
            .find(|capture| {
                capture
                    .get(1)
                    .is_some_and(|name| name.as_str() == operation)
            })
            .and_then(|capture| capture.get(2))
            .map(|capture| capture.as_str().to_owned())
    }

    fn parse_chunk_map(source: &str) -> BTreeMap<String, String> {
        let mut chunks = BTreeMap::new();
        let Ok(pattern) = Regex::new(r#"(\d+):"([^"]+)""#) else {
            return chunks;
        };
        for capture in pattern.captures_iter(source) {
            if let (Some(id), Some(name)) = (capture.get(1), capture.get(2)) {
                chunks.insert(id.as_str().to_owned(), name.as_str().to_owned());
            }
        }
        chunks
    }

    fn fetch_playlist_query_hash(&self) -> Result<String, String> {
        if let Some(hash) = self
            .gql_hashes
            .lock()
            .map_err(|_| "Spotify query hash cache is unavailable".to_owned())?
            .get("fetchPlaylist")
            .cloned()
        {
            return Ok(hash);
        }

        let (bundle_url, bundle) = self.web_player_bundle()?;
        if let Some(hash) = Self::parse_operation_hash(&bundle, "fetchPlaylist") {
            self.gql_hashes
                .lock()
                .map_err(|_| "Spotify query hash cache is unavailable".to_owned())?
                .insert("fetchPlaylist".to_owned(), hash.clone());
            return Ok(hash);
        }

        let dictionary_pattern = Regex::new(r#"\{(\d+:"[^"]+"(?:,\d+:"[^"]+")*)}"#)
            .map_err(|error| error.to_string())?;
        let dictionaries = dictionary_pattern
            .captures_iter(&bundle)
            .filter_map(|capture| capture.get(1).map(|value| value.as_str().to_owned()))
            .collect::<Vec<_>>();
        if dictionaries.len() < 5 {
            return Err("Spotify's web player chunk index was not recognized.".to_owned());
        }

        let hash_map = Self::parse_chunk_map(&dictionaries[3]);
        let name_map = Self::parse_chunk_map(&dictionaries[4]);
        let cdn_base = bundle_url
            .rsplit_once('/')
            .map(|(base, _)| base.to_owned())
            .ok_or_else(|| "Spotify's web player bundle URL is invalid.".to_owned())?;

        for (id, chunk_name) in name_map.into_iter().take(200) {
            let Some(chunk_hash) = hash_map.get(&id) else {
                continue;
            };
            let chunk_url = format!("{cdn_base}/{chunk_name}.{chunk_hash}.js");
            if let Ok(chunk) = self.request("GET", &chunk_url, BTreeMap::new(), None)
                && let Some(hash) = Self::parse_operation_hash(&chunk, "fetchPlaylist")
            {
                self.gql_hashes
                    .lock()
                    .map_err(|_| "Spotify query hash cache is unavailable".to_owned())?
                    .insert("fetchPlaylist".to_owned(), hash.clone());
                return Ok(hash);
            }
        }

        Err("Spotify's web-player bundle did not contain the playlist query hash.".to_owned())
    }

    fn resolve_graphql_hash(&self, operation: &str, fallback: &str) -> String {
        if let Ok(cache) = self.gql_hashes.lock()
            && let Some(hash) = cache.get(operation)
        {
            return hash.clone();
        }
        if operation == "fetchPlaylist"
            && let Ok(hash) = self.fetch_playlist_query_hash()
        {
            return hash;
        }
        fallback.to_owned()
    }

    fn graphql(&self, operation: &str, hash: &str, variables: Value) -> Result<Value, String> {
        let token = self.access_token()?;
        let hash = self.resolve_graphql_hash(operation, hash);
        self.post_json(
            SPOTIFY_GRAPHQL,
            BTreeMap::from([
                ("Authorization".to_owned(), format!("Bearer {token}")),
                ("App-Platform".to_owned(), "WebPlayer".to_owned()),
                ("Content-Type".to_owned(), "application/json".to_owned()),
                ("Accept".to_owned(), "application/json".to_owned()),
                ("Origin".to_owned(), SPOTIFY_HOME.to_owned()),
                ("Referer".to_owned(), format!("{SPOTIFY_HOME}/")),
            ]),
            &json!({
                "variables": variables,
                "operationName": operation,
                "extensions": {
                    "persistedQuery": {
                        "version": 1,
                        "sha256Hash": hash
                    }
                }
            }),
        )
    }

    fn liked_tracks(&self, limit: u32, offset: u32) -> Result<Value, String> {
        let limit = limit.clamp(1, 50);
        let response = self.graphql(
            "fetchLibraryTracks",
            HASH_LIBRARY_TRACKS,
            json!({"offset": offset, "limit": limit}),
        )?;
        let library = &response["data"]["me"]["library"]["tracks"];
        let total = library["totalCount"].as_u64().unwrap_or(0);
        let items = library["items"].as_array().cloned().unwrap_or_default();
        let tracks = items
            .iter()
            .filter_map(|item| {
                let candidate = item
                    .get("track")
                    .or_else(|| item.get("itemV2").and_then(|value| value.get("data")))
                    .or_else(|| item.get("item").and_then(|value| value.get("data")))?;
                map_track(candidate)
            })
            .collect::<Vec<_>>();
        Ok(page_payload(tracks, total, offset, limit))
    }

    fn playlists(&self, limit: u32, offset: u32) -> Result<Value, String> {
        let limit = limit.clamp(1, 50);
        let response = self.graphql(
            "libraryV3",
            HASH_LIBRARY_V3,
            json!({
                "filters": ["Playlists"],
                "order": Value::Null,
                "textFilter": "",
                "features": ["LIKED_SONGS", "YOUR_EPISODES_V2", "PRERELEASES", "EVENTS"],
                "limit": limit,
                "offset": offset,
                "flatten": false,
                "expandedFolders": [],
                "folderUri": Value::Null,
                "includeFoldersWhenFlattening": true
            }),
        )?;
        let library = &response["data"]["me"]["libraryV3"];
        let total = library["totalCount"].as_u64().unwrap_or(0);
        let items = library["items"].as_array().cloned().unwrap_or_default();
        let playlists = items.iter().filter_map(map_playlist).collect::<Vec<_>>();
        Ok(page_payload(playlists, total, offset, limit))
    }

    fn playlist_tracks(&self, id: &str, limit: u32, offset: u32) -> Result<Value, String> {
        let id = normalize_playlist_id(id)?;
        let limit = limit.clamp(1, 100);
        let response = self.graphql(
            "fetchPlaylist",
            HASH_PLAYLIST,
            json!({
                "uri": format!("spotify:playlist:{id}"),
                "offset": offset,
                "limit": limit,
                "enableWatchFeedEntrypoint": false
            }),
        )?;
        let playlist = &response["data"]["playlistV2"];
        if playlist.is_null() || playlist["__typename"].as_str() != Some("Playlist") {
            return Err("Spotify playlist was not found or is not accessible.".to_owned());
        }
        let total = playlist["content"]["totalCount"].as_u64().unwrap_or(0);
        let items = playlist["content"]["items"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        let tracks = items
            .iter()
            .filter_map(|item| {
                let track = item
                    .get("itemV2")
                    .or_else(|| item.get("item"))
                    .and_then(|item| item.get("data"))?;
                map_track(track)
            })
            .collect::<Vec<_>>();
        Ok(page_payload(tracks, total, offset, limit))
    }
}

fn success(value: Value) -> String {
    json!({"success": true, "data": value}).to_string()
}

fn failure(error: impl Into<String>) -> String {
    json!({"success": false, "error": error.into()}).to_string()
}

fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn now_seconds() -> u64 {
    now_millis() / 1000
}

fn page_payload<T: serde::Serialize>(items: Vec<T>, total: u64, offset: u32, limit: u32) -> Value {
    let next_offset = offset.saturating_add(limit);
    let has_more = (next_offset as u64) < total;
    json!({
        "items": items,
        "total": total,
        "offset": offset,
        "limit": limit,
        "has_more": has_more,
        "next_offset": if has_more { Value::from(next_offset) } else { Value::Null }
    })
}

fn normalize_playlist_id(input: &str) -> Result<String, String> {
    let input = input.trim();
    let path = input
        .strip_prefix("spotify:playlist:")
        .or_else(|| {
            input
                .split("/playlist/")
                .nth(1)
                .map(|tail| tail.split(['?', '#', '/']).next().unwrap_or(""))
        })
        .unwrap_or(input);
    if path.is_empty()
        || !path
            .chars()
            .all(|character| character.is_ascii_alphanumeric())
    {
        return Err("Invalid Spotify playlist ID or link.".to_owned());
    }
    Ok(path.to_owned())
}

fn map_playlist(item: &Value) -> Option<Value> {
    let inner = item.get("item")?;
    let data = inner.get("data")?;
    if inner.get("__typename").and_then(Value::as_str) != Some("PlaylistResponseWrapper")
        && data.get("__typename").and_then(Value::as_str) != Some("Playlist")
    {
        return None;
    }
    let uri = inner
        .get("_uri")
        .or_else(|| inner.get("uri"))
        .or_else(|| data.get("uri"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let id = uri.rsplit(':').next().filter(|value| !value.is_empty())?;
    let name = data
        .get("name")
        .and_then(Value::as_str)
        .unwrap_or("Playlist");
    let images = data
        .get("images")
        .and_then(|images| images.get("items"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let image_url = images
        .first()
        .and_then(|image| image.get("sources"))
        .and_then(Value::as_array)
        .and_then(|sources| sources.first())
        .and_then(|source| source.get("url"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let owner = data
        .get("ownerV2")
        .and_then(|owner| owner.get("data"))
        .and_then(|owner| owner.get("name"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let track_count = data
        .get("content")
        .and_then(|content| content.get("totalCount"))
        .and_then(Value::as_u64)
        .or_else(|| {
            data.get("tracks")
                .and_then(|tracks| tracks.get("totalCount"))
                .and_then(Value::as_u64)
        })
        .unwrap_or(0);
    Some(json!({
        "id": id,
        "name": name,
        "image_url": image_url,
        "owner": owner,
        "track_count": track_count,
        "spotify_url": format!("https://open.spotify.com/playlist/{id}")
    }))
}

fn map_track(input: &Value) -> Option<Value> {
    let track = if input.get("data").is_some() && input.get("name").is_none() {
        input.get("data")?
    } else {
        input
    };
    let uri = track.get("uri").and_then(Value::as_str).unwrap_or_default();
    let id = track
        .get("id")
        .and_then(Value::as_str)
        .or_else(|| uri.rsplit(':').next())
        .filter(|value| !value.is_empty())?;
    let name = track
        .get("name")
        .and_then(Value::as_str)
        .unwrap_or_default();
    if name.is_empty() {
        return None;
    }

    let artist_items = track
        .get("artists")
        .and_then(|artists| artists.get("items"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let artists = if !artist_items.is_empty() {
        artist_items
            .iter()
            .filter_map(|artist| {
                artist
                    .get("profile")
                    .and_then(|profile| profile.get("name"))
                    .and_then(Value::as_str)
                    .or_else(|| artist.get("name").and_then(Value::as_str))
            })
            .collect::<Vec<_>>()
            .join(", ")
    } else {
        track
            .get("artists")
            .and_then(Value::as_array)
            .map(|items| {
                items
                    .iter()
                    .filter_map(|artist| artist.get("name").and_then(Value::as_str))
                    .collect::<Vec<_>>()
                    .join(", ")
            })
            .unwrap_or_default()
    };

    let album = track
        .get("albumOfTrack")
        .or_else(|| track.get("album"))
        .unwrap_or(&Value::Null);
    let album_name = album
        .get("name")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let album_uri = album.get("uri").and_then(Value::as_str).unwrap_or_default();
    let album_id = album_uri.rsplit(':').next().unwrap_or_default();
    let cover_url = album
        .get("coverArt")
        .and_then(|cover| cover.get("sources"))
        .and_then(Value::as_array)
        .and_then(|sources| sources.first())
        .and_then(|source| source.get("url"))
        .and_then(Value::as_str)
        .or_else(|| {
            album
                .get("images")
                .and_then(Value::as_array)
                .and_then(|images| images.first())
                .and_then(|image| image.get("url"))
                .and_then(Value::as_str)
        })
        .unwrap_or_default();
    let duration = track
        .get("trackDuration")
        .and_then(|duration| duration.get("totalMilliseconds"))
        .and_then(Value::as_u64)
        .or_else(|| track.get("duration_ms").and_then(Value::as_u64))
        .unwrap_or(0);
    let artists = if artists.is_empty() {
        "Unknown artist".to_owned()
    } else {
        artists
    };

    Some(json!({
        "id": id,
        "spotify_id": id,
        "name": name,
        "artists": artists,
        "album_name": album_name,
        "album_id": album_id,
        "album_artist": artists,
        "cover_url": cover_url,
        "duration_ms": duration,
        "isrc": track.get("externalIds").and_then(|ids| ids.get("isrc")).and_then(Value::as_str).unwrap_or_default(),
        "track_number": track.get("trackNumber").and_then(Value::as_u64).unwrap_or(0),
        "disc_number": track.get("discNumber").and_then(Value::as_u64).unwrap_or(1),
        "release_date": album.get("date").and_then(|date| date.get("isoString")).and_then(Value::as_str).unwrap_or_default(),
        "provider_id": "spotify-account"
    }))
}

fn js_unescape(input: &str) -> String {
    let mut output = String::with_capacity(input.len());
    let mut chars = input.chars();
    while let Some(character) = chars.next() {
        if character != '\\' {
            output.push(character);
            continue;
        }
        match chars.next() {
            Some('n') => output.push('\n'),
            Some('r') => output.push('\r'),
            Some('t') => output.push('\t'),
            Some('0') => output.push('\0'),
            Some('x') => {
                let hex = chars.by_ref().take(2).collect::<String>();
                if let Some(character) = u32::from_str_radix(&hex, 16).ok().and_then(char::from_u32)
                {
                    output.push(character);
                }
            }
            Some('u') => {
                let hex = chars.by_ref().take(4).collect::<String>();
                if let Some(character) = u32::from_str_radix(&hex, 16).ok().and_then(char::from_u32)
                {
                    output.push(character);
                }
            }
            Some(other) => output.push(other),
            None => {}
        }
    }
    output
}

fn base32_encode(input: &[u8]) -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let mut result = String::new();
    let mut buffer = 0u32;
    let mut bits = 0u8;
    for byte in input {
        buffer = (buffer << 8) | u32::from(*byte);
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            result.push(ALPHABET[((buffer >> bits) & 31) as usize] as char);
        }
    }
    if bits > 0 {
        result.push(ALPHABET[((buffer << (5 - bits)) & 31) as usize] as char);
    }
    result
}

fn base32_decode(input: &str) -> Result<Vec<u8>, String> {
    let mut output = Vec::new();
    let mut buffer = 0u32;
    let mut bits = 0u8;
    for character in input
        .chars()
        .filter(|character| !matches!(character, '=' | ' '))
    {
        let value = match character.to_ascii_uppercase() {
            'A'..='Z' => character.to_ascii_uppercase() as u8 - b'A',
            '2'..='7' => character as u8 - b'2' + 26,
            _ => return Err("Spotify provided an invalid token secret.".to_owned()),
        };
        buffer = (buffer << 5) | u32::from(value);
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            output.push((buffer >> bits) as u8);
        }
    }
    Ok(output)
}

fn generate_totp(secret: &[u8], timestamp_seconds: u64) -> Result<String, String> {
    let secret_encoded = base32_encode(secret);
    let key = base32_decode(&secret_encoded)?;
    let counter = timestamp_seconds / 30;
    let counter_bytes = counter.to_be_bytes();
    let mut mac = Hmac::<Sha1>::new_from_slice(&key)
        .map_err(|_| "Spotify token secret could not be initialized.".to_owned())?;
    mac.update(&counter_bytes);
    let digest = mac.finalize().into_bytes();
    let offset = (digest[digest.len() - 1] & 0x0f) as usize;
    let code = (u32::from(digest[offset] & 0x7f) << 24)
        | (u32::from(digest[offset + 1]) << 16)
        | (u32::from(digest[offset + 2]) << 8)
        | u32::from(digest[offset + 3]);
    Ok(format!("{:06}", code % 1_000_000))
}

#[uniffi::export]
pub fn spotify_account_login(sp_dc: String) -> String {
    let result = client().and_then(|client| client.login(&sp_dc));
    match result {
        Ok(account) => success(account),
        Err(error) => failure(error),
    }
}

#[uniffi::export]
pub fn spotify_account_restore(sp_dc: String) -> String {
    spotify_account_login(sp_dc)
}

#[uniffi::export]
pub fn spotify_account_logout() {
    if let Ok(client) = client()
        && let Ok(mut session) = client.session.lock()
    {
        *session = None;
    }
}

#[uniffi::export]
pub fn spotify_account_me() -> String {
    let result = client().and_then(|client| {
        let token = client.access_token()?;
        client.fetch_profile(&token)
    });
    match result {
        Ok(account) => success(account),
        Err(error) => failure(error),
    }
}

#[uniffi::export]
pub fn spotify_account_liked_tracks(limit: u32, offset: u32) -> String {
    let result = client().and_then(|client| client.liked_tracks(limit, offset));
    match result {
        Ok(page) => success(page),
        Err(error) => failure(error),
    }
}

#[uniffi::export]
pub fn spotify_account_playlists(limit: u32, offset: u32) -> String {
    let result = client().and_then(|client| client.playlists(limit, offset));
    match result {
        Ok(page) => success(page),
        Err(error) => failure(error),
    }
}

#[uniffi::export]
pub fn spotify_account_playlist_tracks(id: String, limit: u32, offset: u32) -> String {
    let result = client().and_then(|client| client.playlist_tracks(&id, limit, offset));
    match result {
        Ok(page) => success(page),
        Err(error) => failure(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn totp_secret_uses_the_current_web_player_obfuscation() {
        let bundle = r#"ej=[{secret:'Ab9_x"z',version:7},{secret:"old!",version:3}]"#;
        let client = client().unwrap();
        let (version, secret) = client.fetch_totp_secret(bundle).unwrap();
        assert_eq!(version, 7);
        assert_eq!(base32_encode(&secret), "G4ZDCMBUGUYDQMZRGE3TINBRGE3Q");
    }

    #[test]
    fn playlist_query_hash_parser_extracts_the_persisted_query() {
        let hash = "a".repeat(64);
        let source = format!(
            r#""searchTracks","query","{}" "fetchPlaylist","query","{}""#,
            "b".repeat(64),
            hash
        );

        assert_eq!(
            SpotifyAccountClient::parse_operation_hash(&source, "fetchPlaylist"),
            Some(hash)
        );
        assert_eq!(
            SpotifyAccountClient::parse_operation_hash(&source, "missingOperation"),
            None
        );
    }

    #[test]
    fn playlist_chunk_maps_pair_names_with_hashes_by_numeric_key() {
        let hashes = SpotifyAccountClient::parse_chunk_map(r#"{7:"hash7",12:"hash12"}"#);
        let names = SpotifyAccountClient::parse_chunk_map(r#"{12:"library",7:"playlist"}"#);

        assert_eq!(hashes.get("7").map(String::as_str), Some("hash7"));
        assert_eq!(names.get("7").map(String::as_str), Some("playlist"));
        assert_eq!(names.get("12").map(String::as_str), Some("library"));
    }

    #[test]
    fn playlist_ids_accept_links_and_spotify_uris() {
        assert_eq!(
            normalize_playlist_id("spotify:playlist:abc123").unwrap(),
            "abc123"
        );
        assert_eq!(
            normalize_playlist_id("https://open.spotify.com/playlist/abc123?si=x").unwrap(),
            "abc123"
        );
        assert!(normalize_playlist_id("https://example.com/track/a").is_err());
    }

    #[test]
    fn track_parser_maps_a_web_player_track_to_app_provider_fields() {
        let track = json!({
            "uri": "spotify:track:t123",
            "name": "Example",
            "artists": {"items":[{"profile":{"name":"Artist"}}]},
            "trackDuration": {"totalMilliseconds": 183000},
            "albumOfTrack": {
                "uri": "spotify:album:a123",
                "name": "Album",
                "coverArt": {"sources":[{"url":"https://i.scdn.co/image/test"}]}
            }
        });
        let mapped = map_track(&track).unwrap();
        assert_eq!(mapped["id"], "t123");
        assert_eq!(mapped["artists"], "Artist");
        assert_eq!(mapped["album_name"], "Album");
        assert_eq!(mapped["duration_ms"], 183000);
    }
}
