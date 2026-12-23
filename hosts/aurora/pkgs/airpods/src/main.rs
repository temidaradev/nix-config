//! AirPods control over Apple's AAP (L2CAP PSM 0x1001) + passive Apple BLE
//! Continuity proximity (0x004C type 0x07), speaking JSON lines.
//!
//! Protocol as reverse engineered by LibrePods (github.com/kavishdevar/librepods):
//!   handshake  00 00 04 00 01 00 02 00 00..      → ack 01 00 04 00 …
//!   features   04 00 04 00 4d 00 d7 00 00..      → ack 04 00 04 00 2b 00 …
//!   notify     04 00 04 00 0f 00 ff ff ff ff     → device starts pushing state
//! Every later packet is `04 00 04 00 <opcode> 00 <payload>`:
//!   04 battery   count, then count × [component, 01, level, status, 01]
//!                component 02 right / 04 left / 08 case; status 01 charging,
//!                02 discharging, 04 not present
//!   06 in-ear    primary, secondary (00 in ear, 01 out, 02 in case)
//!   09 control   id, v1, v2, v3, v4 (both directions: set and notify)
//!   1a rename    01, len, 00, utf-8 name
//!
//! stdin commands: anc off|nc|transparency|adaptive, strength <0-100>,
//! ca|advol|offoption|onebud|swipe|eardetect|casetone|sleep on|off, chime <0-100>,
//! cycle <mask>, mic|pressspeed|holdduration|swipespeed <n>, callcontrol mute|end,
//! eq on|off, eqbands <low> <mid> <high>, headtrack on [hz]|off|recenter,
//! spatial off|fixed|headtrack [hz], rename <name>, connect, disconnect,
//! raw <hex>, refresh.

use std::collections::BTreeMap;
use std::error::Error;
use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::process::{exit, Child, ChildStdin, Command, Stdio};
use std::time::{Duration, Instant};

use bluer::l2cap::{SeqPacket, SocketAddr};
use bluer::monitor::{Monitor, MonitorEvent, MonitorHandle, Pattern, RssiSamplingPeriod, Type};
use bluer::{Adapter, Address, AddressType, Device, Session};
use futures::StreamExt;
use serde::Serialize;
use tokio::io::{AsyncBufReadExt, BufReader, Lines, Stdin};
use tokio::time::{interval, sleep, timeout};

type Res<T> = Result<T, Box<dyn Error>>;
type Input = Lines<BufReader<Stdin>>;

const PSM: u16 = 0x1001;
const APPLE: u32 = 0x004c;
const APPLE_U16: u16 = 0x004c;
const AAP_UUID: &str = "74ec2172-0bad-4d01-8f77-997b2be0722a";

const HANDSHAKE: &str = "00000400010002000000000000000000";
const FEATURES: &str = "040004004d00d700000000000000";
const NOTIFY: &str = "040004000f00ffffffff";

// AAP opcode 0x17: Head-tracking IMU (SensorDataWX / RTBuddy) start/stop packets.
// Only sent on explicit `headtrack on|off` so default operation adds zero BT traffic.
const HEADTRACK_STOP: [u8; 29] = [
    0x04, 0x00, 0x04, 0x00, 0x17, 0x00, 0x00, 0x00, 0x10, 0x00, 0x11, 0x00,
    0x08, 0x7e, 0x10, 0x02, 0x42, 0x0b, 0x08, 0x4e, 0x10, 0x02, 0x1a, 0x05,
    0x01, 0x00, 0x00, 0x00, 0x00,
];

fn headtrack_start(hz: u32) -> Vec<u8> {
    let interval_us = (1_000_000u32 / hz.clamp(5, 100)).to_le_bytes();
    vec![
        0x04, 0x00, 0x04, 0x00, 0x17, 0x00, 0x00, 0x00, 0x10, 0x00, 0x10, 0x00,
        0x08, 0xa1, 0x02, 0x42, 0x0b, 0x08, 0x0e, 0x10, 0x02, 0x1a, 0x05, 0x01,
        interval_us[0], interval_us[1], interval_us[2], interval_us[3],
    ]
}

// control command ids (op 09)
const C_LISTENING: u8 = 0x0d;
const C_EAR_DETECT: u8 = 0x0a;
const C_CYCLE: u8 = 0x1a;
const C_ONE_BUD: u8 = 0x1b;
const C_CHIME: u8 = 0x1f;
const C_SWIPE: u8 = 0x25;
const C_ADVOL: u8 = 0x26;
const C_CA: u8 = 0x28;
const C_STRENGTH: u8 = 0x2e;
const C_CASE_TONE: u8 = 0x31;
const C_OFF_OPTION: u8 = 0x34;
const C_SLEEP: u8 = 0x35;
const C_MIC: u8 = 0x01;
const C_PRESS_SPEED: u8 = 0x17;
const C_HOLD_DURATION: u8 = 0x18;
const C_SWIPE_SPEED: u8 = 0x23;
const C_CALL: u8 = 0x24;

fn debug() -> bool { std::env::var_os("AIRPODS_DEBUG").is_some() }
fn hex(b: &[u8]) -> String { b.iter().map(|b| format!("{b:02x}")).collect() }
fn unhex(s: &str) -> Option<Vec<u8>> {
    let s: String = s.chars().filter(|c| !c.is_whitespace()).collect();
    if s.len() % 2 != 0 { return None }
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).ok()).collect()
}
fn control(id: u8, v: [u8; 4]) -> Vec<u8> { vec![0x04, 0x00, 0x04, 0x00, 0x09, 0x00, id, v[0], v[1], v[2], v[3]] }
fn flag(on: bool) -> u8 { if on { 1 } else { 2 } }

fn clean_name(raw: &str) -> String {
    raw.strip_suffix(" - Find My").unwrap_or(raw).trim().to_string()
}

fn friendly_model(pid: &str, hw_model: &str) -> String {
    match (pid.to_lowercase().as_str(), hw_model) {
        ("2030", _) | (_, "A3440") => "AirPods 5".into(),
        ("2027", _) => "AirPods Pro 3".into(),
        ("201b", _) | (_, "A3055" | "A3056" | "A3057") => "AirPods 4 (ANC)".into(),
        ("2019", _) | (_, "A3050" | "A3053" | "A3054") => "AirPods 4".into(),
        ("2024", _) | (_, "A3047" | "A3048" | "A3049") => "AirPods Pro 2 (USB-C)".into(),
        ("2014", _) | (_, "A2698" | "A2699" | "A2931") => "AirPods Pro 2".into(),
        ("200e", _) | (_, "A2083" | "A2084") => "AirPods Pro".into(),
        ("2013", _) | (_, "A2564" | "A2565") => "AirPods 3".into(),
        ("200f", _) | (_, "A2031" | "A2032") => "AirPods 2".into(),
        ("2002", _) | (_, "A1523" | "A1722") => "AirPods".into(),
        ("201f", _) => "AirPods Max (USB-C)".into(),
        ("200a", _) | (_, "A2096") => "AirPods Max".into(),
        _ if !hw_model.is_empty() => hw_model.into(),
        _ if !pid.is_empty() => format!("AirPods (0x{pid})"),
        _ => "AirPods".into(),
    }
}

#[derive(Serialize, Clone, Default, PartialEq)]
struct Pod { level: i32, charging: bool }

#[derive(Serialize, Clone, Default, PartialEq)]
struct Info { model: String, serial: String, firmware: String }

#[derive(Serialize, Clone, Default, PartialEq)]
struct Eq { on: bool, low: i32, mid: i32, high: i32 }

#[derive(Serialize, Clone, Default, PartialEq, Debug)]
#[serde(rename_all = "camelCase")]
struct HeadPose {
    qw: f32,
    qx: f32,
    qy: f32,
    qz: f32,
    yaw: f32,
    pitch: f32,
    roll: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    gyro: Option<[f32; 3]>,
    #[serde(skip_serializing_if = "Option::is_none")]
    accel: Option<[f32; 3]>,
}

#[derive(Serialize, Clone, Default, PartialEq)]
#[serde(rename_all = "camelCase")]
struct Nearby {
    model: String,
    model_name: String,
    left: Option<Pod>,
    right: Option<Pod>,
    case: Option<Pod>,
    lid_open: bool,
    rssi: i16,
}

#[derive(Serialize, Default)]
#[serde(rename_all = "camelCase")]
struct State {
    info: Option<Info>,
    eq: Option<Eq>,
    /// Conversation Awareness: the wearer is talking right now
    speaking: bool,
    /// 0 auto, 1 always right, 2 always left
    mic: Option<i32>,
    /// 0 default, 1 slower, 2 slowest
    press_speed: Option<i32>,
    hold_duration: Option<i32>,
    /// 1 default, 2 longer, 3 longest
    swipe_speed: Option<i32>,
    /// "mute": press once mutes, twice hangs up; "end": the other way round
    call_control: Option<&'static str>,
    connected: bool,
    name: String,
    address: String,
    model: String,
    model_name: String,
    left: Option<Pod>,
    right: Option<Pod>,
    case: Option<Pod>,
    /// "ear" | "out" | "case"
    left_ear: Option<&'static str>,
    right_ear: Option<&'static str>,
    /// "off" | "nc" | "transparency" | "adaptive"
    anc: Option<&'static str>,
    strength: Option<i32>,
    conversation: Option<bool>,
    adaptive_volume: Option<bool>,
    off_option: Option<bool>,
    one_bud: Option<bool>,
    swipe: Option<bool>,
    ear_detect: Option<bool>,
    case_tone: Option<bool>,
    sleep_detect: Option<bool>,
    chime: Option<i32>,
    /// press-and-hold cycle bitmask: 1 off, 2 nc, 4 transparency, 8 adaptive
    cycle: Option<i32>,
    /// Head-tracking IMU streaming active (explicitly toggled via `headtrack on|off`)
    head_tracking: bool,
    /// Latest head orientation quaternion & Euler angles while head tracking is active
    head_pose: Option<HeadPose>,
    /// Opt-in PipeWire SOFA HRTF Spatial Audio mode: "off" | "fixed" | "headtrack"
    spatial: String,
    /// Whether a SOFA HRTF dataset (MIT KEMAR) is present on this system
    spatial_available: bool,
    /// Passive BLE proximity state (Apple Continuity 0x004C type 0x07)
    nearby: Option<Nearby>,
    /// Whether a paired AirPods device exists in BlueZ (enables 1-click connect)
    paired_address: String,
    paired_name: String,
    /// every control value seen, id → hex, for poking at unknown ones
    controls: BTreeMap<String, String>,
    #[serde(skip)]
    primary_left: bool,
    #[serde(skip)]
    aap_case: Option<Pod>,
    #[serde(skip)]
    nearby_seen: Option<Instant>,
    #[serde(skip)]
    head_raw_quat: Option<[f32; 4]>,
    #[serde(skip)]
    head_zero_inv: Option<[f32; 4]>,
    #[serde(skip)]
    head_last_emit: Option<Instant>,
    #[serde(skip)]
    spatial_started_imu: bool,
}

const MODES: [&str; 4] = ["off", "nc", "transparency", "adaptive"];

fn on_off(v: u8) -> Option<bool> { match v { 1 => Some(true), 2 => Some(false), _ => None } }

fn round_dp(v: f32, scale: f32) -> f32 { (v * scale).round() / scale }

fn quat_norm(q: [f32; 4]) -> [f32; 4] {
    let n = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]).sqrt();
    if n > 1e-6 { [q[0] / n, q[1] / n, q[2] / n, q[3] / n] } else { [1.0, 0.0, 0.0, 0.0] }
}

fn quat_mul(a: [f32; 4], b: [f32; 4]) -> [f32; 4] {
    quat_norm([
        a[0] * b[0] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3],
        a[0] * b[1] + a[1] * b[0] + a[2] * b[3] - a[3] * b[2],
        a[0] * b[2] - a[1] * b[3] + a[2] * b[0] + a[3] * b[1],
        a[0] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[0],
    ])
}

fn quat_conj(q: [f32; 4]) -> [f32; 4] { [q[0], -q[1], -q[2], -q[3]] }

fn quat_rotate_vec(q: [f32; 4], v: [f32; 3]) -> [f32; 3] {
    let qv = [0.0, v[0], v[1], v[2]];
    let r = quat_mul(quat_mul(q, qv), quat_conj(q));
    [r[1], r[2], r[3]]
}

/// Convert a unit vector in SOFA Cartesian coordinates (+X forward, +Y left, +Z up)
/// to spherical (azimuth_deg in [-180, 180], elevation_deg in [-90, 90]).
fn vec_to_sofa_deg(v: [f32; 3]) -> (f32, f32) {
    let az = v[1].atan2(v[0]).to_degrees();
    let el = v[2].atan2(v[0].hypot(v[1])).to_degrees();
    (round_dp(az, 10.0), round_dp(el, 10.0))
}

/// Virtual stereo speakers anchored to the screen (+30 deg left, -30 deg right)
/// transformed into the listener's head frame via `q_conj(q_rel)`.
const VIRTUAL_FL_AZ_DEG: f32 = 30.0;
const VIRTUAL_FR_AZ_DEG: f32 = -30.0;

fn spatial_speaker_angles(q_rel: [f32; 4]) -> ((f32, f32), (f32, f32)) {
    let inv = quat_conj(quat_norm(q_rel));
    let fl_rad = VIRTUAL_FL_AZ_DEG.to_radians();
    let fr_rad = VIRTUAL_FR_AZ_DEG.to_radians();
    let fl_head = quat_rotate_vec(inv, [fl_rad.cos(), fl_rad.sin(), 0.0]);
    let fr_head = quat_rotate_vec(inv, [fr_rad.cos(), fr_rad.sin(), 0.0]);
    (vec_to_sofa_deg(fl_head), vec_to_sofa_deg(fr_head))
}

fn find_sofa_path() -> Option<String> {
    if let Ok(p) = std::env::var("AIRPODS_SOFA_PATH") {
        if !p.is_empty() && PathBuf::from(&p).is_file() {
            return Some(p);
        }
    }
    for cand in [
        "/etc/airpods/MIT_KEMAR_normal_pinna.sofa",
        "/run/current-system/sw/share/libmysofa/MIT_KEMAR_normal_pinna.sofa",
        "/usr/share/libmysofa/MIT_KEMAR_normal_pinna.sofa",
        "/etc/airpods/default.sofa",
    ] {
        if PathBuf::from(cand).is_file() {
            return Some(cand.to_string());
        }
    }
    if let Ok(entries) = fs::read_dir("/nix/store") {
        for ent in entries.flatten() {
            let name = ent.file_name();
            let s = name.to_string_lossy();
            if s.contains("-libmysofa-") && !s.ends_with(".drv") {
                let p = ent.path().join("share/libmysofa/MIT_KEMAR_normal_pinna.sofa");
                if p.is_file() {
                    return Some(p.to_string_lossy().into_owned());
                }
            }
        }
    }
    None
}

const SPATIAL_NODE_IN: &str = "airpods.spatial.in";
const SPATIAL_NODE_OUT: &str = "airpods.spatial.out";

fn pw_find_node(predicate: impl Fn(&serde_json::Value) -> bool) -> Option<(u32, String)> {
    let out = Command::new("pw-dump").output().ok()?;
    if !out.status.success() { return None }
    let list: Vec<serde_json::Value> = serde_json::from_slice(&out.stdout).ok()?;
    for item in list {
        if predicate(&item) {
            let id = item.get("id")?.as_u64()? as u32;
            let name = item
                .get("info")
                .and_then(|i| i.get("props"))
                .and_then(|p| p.get("node.name"))
                .and_then(|n| n.as_str())
                .unwrap_or("")
                .to_string();
            return Some((id, name));
        }
    }
    None
}

fn find_airpods_pw_sink(addr: &str) -> Option<(u32, String)> {
    if addr.is_empty() { return None }
    let tag = addr.replace(':', "_");
    pw_find_node(|item| {
        let props = item.get("info").and_then(|i| i.get("props"));
        let Some(props) = props else { return false };
        let class = props.get("media.class").and_then(|v| v.as_str()).unwrap_or("");
        let name = props.get("node.name").and_then(|v| v.as_str()).unwrap_or("");
        class == "Audio/Sink" && name.contains(&tag)
    })
}

fn build_spatial_conf(sofa_path: &str, target_sink: Option<&str>) -> String {
    let escaped_sofa = sofa_path.replace('\\', "\\\\").replace('"', "\\\"");
    let target_line = match target_sink {
        Some(t) if !t.is_empty() => format!("                target.object = \"{}\"\n                node.dont-fallback = true\n", t.replace('"', "\\\"")),
        _ => String::new(),
    };
    format!(
        r#"context.spa-libs = {{
    audio.convert.* = audioconvert/libspa-audioconvert
    support.*       = support/libspa-support
}}
context.modules = [
    {{ name = libpipewire-module-rt args = {{ }} flags = [ ifexists nofail ] }}
    {{ name = libpipewire-module-protocol-native }}
    {{ name = libpipewire-module-client-node }}
    {{ name = libpipewire-module-adapter }}
    {{ name = libpipewire-module-filter-chain
        args = {{
            node.description = "AirPods Spatial Audio"
            media.name       = "AirPods Spatial Audio"
            filter.graph = {{
                nodes = [
                    {{
                        type   = sofa
                        label  = spatializer
                        name   = spFL
                        config = {{
                            filename = "{escaped_sofa}"
                        }}
                        control = {{
                            "Azimuth"   = {VIRTUAL_FL_AZ_DEG:.1}
                            "Elevation" = 0.0
                            "Radius"    = 1.5
                        }}
                    }}
                    {{
                        type   = sofa
                        label  = spatializer
                        name   = spFR
                        config = {{
                            filename = "{escaped_sofa}"
                        }}
                        control = {{
                            "Azimuth"   = {VIRTUAL_FR_AZ_DEG:.1}
                            "Elevation" = 0.0
                            "Radius"    = 1.5
                        }}
                    }}
                    {{ type = builtin label = mixer name = mixL }}
                    {{ type = builtin label = mixer name = mixR }}
                ]
                links = [
                    {{ output = "spFL:Out L" input = "mixL:In 1" }}
                    {{ output = "spFR:Out L" input = "mixL:In 2" }}
                    {{ output = "spFL:Out R" input = "mixR:In 1" }}
                    {{ output = "spFR:Out R" input = "mixR:In 2" }}
                ]
                inputs  = [ "spFL:In" "spFR:In" ]
                outputs = [ "mixL:Out" "mixR:Out" ]
            }}
            capture.props = {{
                node.name        = "{SPATIAL_NODE_IN}"
                node.description = "AirPods Spatial Audio"
                media.class      = Audio/Sink
                audio.channels   = 2
                audio.position   = [ FL FR ]
                priority.driver  = 1500
                priority.session = 1500
                node.virtual     = false
                device.icon-name = "audio-headphones"
            }}
            playback.props = {{
                node.name      = "{SPATIAL_NODE_OUT}"
                node.passive   = true
                audio.channels = 2
                audio.position = [ FL FR ]
{target_line}            }}
        }}
    }}
]
"#
    )
}

/// On-demand PipeWire SOFA spatializer filter-chain + persistent `pw-cli` pipe.
/// Spawned only while Spatial Audio is enabled; dropped cleanly on off/disconnect.
struct SpatialEngine {
    pw_child: Child,
    cli_child: Option<Child>,
    cli_stdin: Option<ChildStdin>,
    node_id: u32,
    conf_path: PathBuf,
    restore_sink: Option<String>,
    last_angles: ((f32, f32), (f32, f32)),
    last_update: Option<Instant>,
}

impl SpatialEngine {
    async fn start(sofa_path: &str, airpods_addr: &str) -> Result<Self, String> {
        let target = find_airpods_pw_sink(airpods_addr);
        let target_name = target.as_ref().map(|(_, n)| n.clone());
        let dir = std::env::var("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from("/tmp"));
        let conf_path = dir.join(format!("airpods-spatial-{}.conf", std::process::id()));
        let conf = build_spatial_conf(sofa_path, target_name.as_deref());
        fs::write(&conf_path, conf).map_err(|e| format!("write spatial conf: {e}"))?;

        let mut pw_child = Command::new("pipewire")
            .arg("-c")
            .arg(&conf_path)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| {
                let _ = fs::remove_file(&conf_path);
                format!("spawn pipewire spatializer: {e}")
            })?;

        let mut node_id = None;
        for _ in 0..20 {
            sleep(Duration::from_millis(100)).await;
            if let Some((id, _)) = pw_find_node(|item| {
                item.get("info")
                    .and_then(|i| i.get("props"))
                    .and_then(|p| p.get("node.name"))
                    .and_then(|n| n.as_str())
                    == Some(SPATIAL_NODE_IN)
            }) {
                node_id = Some(id);
                break;
            }
            if pw_child.try_wait().ok().flatten().is_some() {
                break;
            }
        }
        let Some(node_id) = node_id else {
            let _ = pw_child.kill();
            let _ = pw_child.wait();
            let _ = fs::remove_file(&conf_path);
            return Err("spatializer PipeWire node did not appear".into());
        };

        // Route desktop audio to the spatializer sink.
        let _ = Command::new("wpctl")
            .args(["set-default", &node_id.to_string()])
            .status();

        let (cli_child, cli_stdin) = match Command::new("pw-cli")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(mut c) => {
                let stdin = c.stdin.take();
                (Some(c), stdin)
            }
            Err(_) => (None, None),
        };

        Ok(Self {
            pw_child,
            cli_child,
            cli_stdin,
            node_id,
            conf_path,
            restore_sink: target_name,
            last_angles: ((VIRTUAL_FL_AZ_DEG, 0.0), (VIRTUAL_FR_AZ_DEG, 0.0)),
            last_update: None,
        })
    }

    fn update_angles(&mut self, angles: ((f32, f32), (f32, f32)), force: bool) {
        let ((fl_az, fl_el), (fr_az, fr_el)) = angles;
        let ((pfl_az, pfl_el), (pfr_az, pfr_el)) = self.last_angles;
        let max_delta = (fl_az - pfl_az)
            .abs()
            .max((fl_el - pfl_el).abs())
            .max((fr_az - pfr_az).abs())
            .max((fr_el - pfr_el).abs());
        if !force {
            if max_delta < 0.4 {
                return;
            }
            if self.last_update.is_some_and(|t| t.elapsed() < Duration::from_millis(33)) {
                return;
            }
        }
        let Some(ref mut stdin) = self.cli_stdin else { return };
        let cmd = format!(
            "s {} Props '{{ params = [ \"spFL:Azimuth\" {:.1} \"spFL:Elevation\" {:.1} \"spFR:Azimuth\" {:.1} \"spFR:Elevation\" {:.1} ] }}'\n",
            self.node_id, fl_az, fl_el, fr_az, fr_el
        );
        if stdin.write_all(cmd.as_bytes()).is_ok() && stdin.flush().is_ok() {
            self.last_angles = angles;
            self.last_update = Some(Instant::now());
        }
    }
}

impl Drop for SpatialEngine {
    fn drop(&mut self) {
        self.cli_stdin.take();
        if let Some(ref mut c) = self.cli_child {
            let _ = c.kill();
            let _ = c.wait();
        }
        let _ = self.pw_child.kill();
        let _ = self.pw_child.wait();
        let _ = fs::remove_file(&self.conf_path);
        if let Some(ref sink) = self.restore_sink {
            let _ = Command::new("pactl")
                .args(["set-default-sink", sink])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    }
}

fn quat_to_euler_deg(q: [f32; 4]) -> (f32, f32, f32) {
    let [w, x, y, z] = q;
    let roll = (2.0 * (w * x + y * z)).atan2(1.0 - 2.0 * (x * x + y * y)).to_degrees();
    let pitch = (2.0 * (w * y - z * x)).clamp(-1.0, 1.0).asin().to_degrees();
    let yaw = (2.0 * (w * z + x * y)).atan2(1.0 - 2.0 * (y * y + z * z)).to_degrees();
    (yaw, pitch, roll)
}

fn euler_deg_to_quat(yaw_deg: f32, pitch_deg: f32, roll_deg: f32) -> [f32; 4] {
    let (hy, hp, hr) = (yaw_deg.to_radians() * 0.5, pitch_deg.to_radians() * 0.5, roll_deg.to_radians() * 0.5);
    let (cy, sy) = (hy.cos(), hy.sin());
    let (cp, sp) = (hp.cos(), hp.sin());
    let (cr, sr) = (hr.cos(), hr.sin());
    quat_norm([
        cr * cp * cy + sr * sp * sy,
        sr * cp * cy - cr * sp * sy,
        cr * sp * cy + sr * cp * sy,
        cr * cp * sy - sr * sp * cy,
    ])
}

fn read_varint(buf: &[u8], pos: &mut usize) -> Option<u64> {
    let mut val = 0u64;
    let mut shift = 0u32;
    while *pos < buf.len() && shift < 64 {
        let b = buf[*pos];
        *pos += 1;
        val |= ((b & 0x7f) as u64) << shift;
        if (b & 0x80) == 0 { return Some(val) }
        shift += 7;
    }
    None
}

/// Recursively scan a protobuf message for a 58-byte `devmotion6` / `SensorDataWX`
/// motion block (or a 59-byte InputReport with leading report-type byte `0x01`).
fn find_motion_block(buf: &[u8], depth: u8) -> Option<&[u8]> {
    if depth > 4 || buf.is_empty() { return None }
    let mut pos = 0;
    while pos < buf.len() {
        let tag = read_varint(buf, &mut pos)?;
        let field = tag >> 3;
        let wire = (tag & 0x07) as u8;
        if field == 0 { return None }
        match wire {
            0 => { read_varint(buf, &mut pos)?; }
            1 => { pos = pos.checked_add(8)?; if pos > buf.len() { return None } }
            2 => {
                let len = read_varint(buf, &mut pos)? as usize;
                let end = pos.checked_add(len)?;
                if end > buf.len() { return None }
                let slice = &buf[pos..end];
                pos = end;
                if len == 58 { return Some(slice) }
                if len == 59 && slice[0] == 0x01 { return Some(&slice[1..]) }
                if len >= 60 {
                    if let Some(found) = find_motion_block(slice, depth + 1) { return Some(found) }
                }
            }
            5 => { pos = pos.checked_add(4)?; if pos > buf.len() { return None } }
            _ => return None,
        }
    }
    None
}

fn i16_le(b: &[u8], off: usize) -> i16 { i16::from_le_bytes([b[off], b[off + 1]]) }

fn parse_motion_block(block: &[u8]) -> Option<([f32; 4], Option<[f32; 3]>, Option<[f32; 3]>)> {
    if block.len() < 44 { return None }
    let qx = i16_le(block, 20) as f32 / 32768.0;
    let qy = i16_le(block, 22) as f32 / 32768.0;
    let qz = i16_le(block, 24) as f32 / 32768.0;
    let norm_sq = qx * qx + qy * qy + qz * qz;
    if norm_sq > 1.05 { return None }
    let qw = (1.0 - norm_sq.min(1.0)).sqrt();
    let q = quat_norm([qw, qx, qy, qz]);
    let gyro = [
        round_dp(i16_le(block, 26) as f32 * 0.122, 10.0),
        round_dp(i16_le(block, 28) as f32 * 0.122, 10.0),
        round_dp(i16_le(block, 30) as f32 * 0.122, 10.0),
    ];
    let accel = [
        round_dp(i16_le(block, 38) as f32 / 1000.0, 1000.0),
        round_dp(i16_le(block, 40) as f32 / 1000.0, 1000.0),
        round_dp(i16_le(block, 42) as f32 / 1000.0, 1000.0),
    ];
    Some((q, Some(gyro), Some(accel)))
}

/// Parse an AAP opcode 0x17 head-tracking IMU packet.
/// Supports both protobuf-wrapped 58/59-byte SensorDataWX/devmotion6 frames and
/// LibrePods' classic 0x17 orientation layout (len >= 70, p[8] == 0x10).
fn parse_headtrack_packet(p: &[u8]) -> Option<([f32; 4], Option<[f32; 3]>, Option<[f32; 3]>)> {
    if p.len() < 16 || p[..6] != [0x04, 0x00, 0x04, 0x00, 0x17, 0x00] { return None }
    // 1. Protobuf-relative 58/59-byte SensorDataWX block (after 12-byte 0x17 header)
    let pb_len = u16::from_le_bytes([p[10], p[11]]) as usize;
    let pb_slice = if pb_len > 0 && 12 + pb_len <= p.len() { &p[12..12 + pb_len] } else { &p[12..] };
    if let Some(block) = find_motion_block(pb_slice, 0) {
        if let Some(parsed) = parse_motion_block(block) { return Some(parsed) }
    }
    // 2. Fallback: LibrePods classic 0x17 orientation offsets (43, 45, 47)
    if p.len() >= 70 && p[8] == 0x10 {
        let o2 = i16_le(p, 45) as f32;
        let o3 = i16_le(p, 47) as f32;
        let pitch = (((o2 + o3) * 0.5) / 32000.0 * 180.0).clamp(-90.0, 90.0);
        let yaw = (((o2 - o3) * 0.5) / 32000.0 * 180.0).clamp(-70.0, 70.0);
        return Some((euler_deg_to_quat(yaw, pitch, 0.0), None, None));
    }
    None
}

fn build_head_pose(raw_q: [f32; 4], zero_inv: Option<[f32; 4]>, gyro: Option<[f32; 3]>, accel: Option<[f32; 3]>) -> HeadPose {
    let q = match zero_inv {
        Some(inv) => quat_mul(inv, raw_q),
        None => raw_q,
    };
    let (yaw, pitch, roll) = quat_to_euler_deg(q);
    HeadPose {
        qw: round_dp(q[0], 1000.0),
        qx: round_dp(q[1], 1000.0),
        qy: round_dp(q[2], 1000.0),
        qz: round_dp(q[3], 1000.0),
        yaw: round_dp(yaw, 10.0),
        pitch: round_dp(pitch, 10.0),
        roll: round_dp(roll, 10.0),
        gyro,
        accel,
    }
}

fn parse_apple_proximity(data: &[u8], rssi: i16) -> Option<Nearby> {
    // Apple Continuity Proximity Pairing: type 0x07, len 0x19 (>= 9 bytes)
    if data.len() < 9 || data[0] != 0x07 || data[1] < 0x19 { return None }
    let pid = format!("{:02x}{:02x}", data[3], data[4]);
    let status = data[5];
    let flipped = (status & 0x20) == 0;
    let pod_val = |nibble: u8, charging: bool| -> Option<Pod> {
        if nibble <= 10 { Some(Pod { level: (nibble as i32) * 10, charging }) } else { None }
    };
    let prim_lvl = data[6] & 0x0f;
    let sec_lvl = (data[6] >> 4) & 0x0f;
    let case_lvl = data[7] & 0x0f;
    let chg = (data[7] >> 4) & 0x0f;
    let prim = pod_val(prim_lvl, (chg & 0x01) != 0);
    let sec = pod_val(sec_lvl, (chg & 0x02) != 0);
    let case = pod_val(case_lvl, (chg & 0x04) != 0);
    let (left, right) = if flipped { (sec, prim) } else { (prim, sec) };
    let lid_open = (data[8] & 0x08) == 0;
    let model_name = friendly_model(&pid, "");
    Some(Nearby { model: pid, model_name, left, right, case, lid_open, rssi })
}

impl State {
    fn emit(&self) {
        if let Ok(s) = serde_json::to_string(self) { println!("{s}") }
    }

    fn update_nearby(&mut self, next: Option<Nearby>) -> bool {
        let mut changed = false;
        if let Some(ref nb) = next {
            self.nearby_seen = Some(Instant::now());
            // Merge BLE case battery when AAP omits case (both buds out of case)
            if self.connected && self.aap_case.is_none() && nb.case.is_some()
                && (self.model.is_empty() || nb.model.eq_ignore_ascii_case(&self.model))
                && self.case != nb.case
            {
                self.case = nb.case.clone();
                changed = true;
            }
        }
        if self.nearby != next {
            self.nearby = next;
            changed = true;
        }
        changed
    }

    fn expire_nearby(&mut self) -> bool {
        if self.nearby.is_some()
            && self.nearby_seen.is_some_and(|t| t.elapsed() > Duration::from_secs(12))
        {
            self.nearby = None;
            self.nearby_seen = None;
            return true;
        }
        false
    }

    fn handle(&mut self, p: &[u8]) -> bool {
        if p.len() < 6 || p[..4] != [0x04, 0x00, 0x04, 0x00] { return false }
        let op = p[4];
        let d = &p[6..];
        match op {
            0x04 if !d.is_empty() => {
                let n = d[0] as usize;
                let mut first = true;
                for c in d[1..].chunks(5).take(n) {
                    if c.len() < 4 { break }
                    let pod = if c[3] == 0x04 { None } else { Some(Pod { level: c[2] as i32, charging: c[3] == 0x01 }) };
                    match c[0] {
                        0x04 => { self.left = pod; if first { self.primary_left = true } }
                        0x02 => { self.right = pod; if first { self.primary_left = false } }
                        0x08 => {
                            self.aap_case = pod.clone();
                            self.case = pod.or_else(|| self.nearby.as_ref().and_then(|nb| nb.case.clone()));
                        }
                        _ => {}
                    }
                    first = false;
                }
                true
            }
            0x06 if d.len() >= 2 => {
                let ear = |b: u8| match b { 0 => Some("ear"), 1 => Some("out"), 2 => Some("case"), _ => None };
                let (a, b) = (ear(d[0]), ear(d[1]));
                if self.primary_left { self.left_ear = a; self.right_ear = b } else { self.right_ear = a; self.left_ear = b }
                true
            }
            0x09 if d.len() >= 2 => {
                let (id, v) = (d[0], d[1]);
                self.controls.insert(format!("{id:02x}"), hex(&d[1..]));
                match id {
                    C_LISTENING => self.anc = MODES.get((v as usize).wrapping_sub(1)).copied(),
                    C_STRENGTH => self.strength = Some(v as i32),
                    C_CA => self.conversation = on_off(v),
                    C_ADVOL => self.adaptive_volume = on_off(v),
                    C_OFF_OPTION => self.off_option = on_off(v),
                    C_ONE_BUD => self.one_bud = on_off(v),
                    C_SWIPE => self.swipe = on_off(v),
                    C_EAR_DETECT => self.ear_detect = on_off(v),
                    C_CASE_TONE => self.case_tone = on_off(v),
                    C_SLEEP => self.sleep_detect = on_off(v),
                    C_CHIME => self.chime = Some(v as i32),
                    C_CYCLE => self.cycle = Some(v as i32),
                    C_MIC => self.mic = Some(v as i32),
                    C_PRESS_SPEED => self.press_speed = Some(v as i32),
                    C_HOLD_DURATION => self.hold_duration = Some(v as i32),
                    C_SWIPE_SPEED => self.swipe_speed = Some(v as i32),
                    C_CALL if d.len() >= 3 => self.call_control = match d[2] { 0x03 => Some("mute"), 0x02 => Some("end"), _ => None },
                    _ => {}
                }
                true
            }
            // Head-tracking IMU frames (opcode 0x17): ignored unless user enabled `headtrack on`
            0x17 if self.head_tracking => {
                let Some((raw_q, gyro, accel)) = parse_headtrack_packet(p) else { return false };
                self.head_raw_quat = Some(raw_q);
                let pose = build_head_pose(raw_q, self.head_zero_inv, gyro, accel);
                let now = Instant::now();
                let throttled = self.head_last_emit.is_some_and(|t| now.duration_since(t) < Duration::from_millis(33));
                self.head_pose = Some(pose);
                if throttled { return false }
                self.head_last_emit = Some(now);
                true
            }
            // device info: NUL-separated strings, the first two are binary
            0x1d => {
                let mut parts = d.split(|b| *b == 0).filter(|s| !s.is_empty()).map(|s| String::from_utf8_lossy(s).into_owned());
                parts.next();
                parts.next();
                let s: Vec<String> = parts.collect();
                // name, model, manufacturer, serial, version1 (firmware), version2, …
                let hw_model = s.get(1).cloned().unwrap_or_default();
                self.model_name = friendly_model(&self.model, &hw_model);
                self.info = Some(Info {
                    model: hw_model,
                    serial: s.get(3).cloned().unwrap_or_default(),
                    firmware: s.get(4).cloned().unwrap_or_default(),
                });
                true
            }
            // custom EQ: len(2, LE) 01 state low mid high; state 2 = on
            0x63 if d.len() >= 7 => {
                self.eq = Some(Eq { on: d[3] == 2, low: d[4] as i32, mid: d[5] as i32, high: d[6] as i32 });
                true
            }
            // Conversation Awareness events: 01 voice started, 08/09 feature
            // toggled, anything else voice ended (as LibrePods reads it)
            0x4b if p.len() >= 10 => {
                let speaking = match p[9] { 0x01 => true, 0x08 | 0x09 => return false, _ => false };
                if speaking == self.speaking { return false }
                self.speaking = speaking;
                true
            }
            _ => false,
        }
    }

    /// Packets to send for a stdin command; updates state optimistically.
    fn command(&mut self, line: &str) -> Option<Vec<Vec<u8>>> {
        let (cmd, arg) = line.split_once(' ').unwrap_or((line, ""));
        let arg = arg.trim();
        let on = arg == "on";
        let mut set = |id: u8, field: &mut Option<bool>| { *field = Some(on); Some(vec![control(id, [flag(on), 0, 0, 0])]) };
        match cmd {
            "anc" => {
                let i = MODES.iter().position(|m| *m == arg)?;
                self.anc = Some(MODES[i]);
                Some(vec![control(C_LISTENING, [i as u8 + 1, 0, 0, 0])])
            }
            "strength" => {
                let v: u8 = arg.parse::<u8>().ok()?.min(100);
                self.strength = Some(v as i32);
                Some(vec![control(C_STRENGTH, [v, 0, 0, 0])])
            }
            "chime" => {
                let v: u8 = arg.parse::<u8>().ok()?.min(100);
                self.chime = Some(v as i32);
                Some(vec![control(C_CHIME, [v, 0x50, 0, 0])])
            }
            "mic" | "pressspeed" | "holdduration" | "swipespeed" => {
                let v: u8 = arg.parse().ok()?;
                let (id, max, field) = match cmd {
                    "mic" => (C_MIC, 2, &mut self.mic),
                    "pressspeed" => (C_PRESS_SPEED, 2, &mut self.press_speed),
                    "holdduration" => (C_HOLD_DURATION, 2, &mut self.hold_duration),
                    _ => (C_SWIPE_SPEED, 3, &mut self.swipe_speed),
                };
                if v > max { return None }
                *field = Some(v as i32);
                Some(vec![control(id, [v, 0, 0, 0])])
            }
            "callcontrol" => {
                let (code, name) = match arg { "mute" => (0x03, "mute"), "end" => (0x02, "end"), _ => return None };
                self.call_control = Some(name);
                Some(vec![control(C_CALL, [0x00, code, 0, 0])])
            }
            "eq" | "eqbands" => {
                // never invent bands: only change an EQ the AirPods have reported
                let mut eq = self.eq.clone()?;
                if cmd == "eq" {
                    eq.on = on;
                } else {
                    let v: Vec<i32> = arg.split_whitespace().filter_map(|x| x.parse().ok()).collect();
                    if v.len() != 3 { return None }
                    (eq.low, eq.mid, eq.high) = (v[0].clamp(0, 100), v[1].clamp(0, 100), v[2].clamp(0, 100));
                }
                let p = vec![0x04, 0x00, 0x04, 0x00, 0x63, 0x00, 0x05, 0x00, 0x01, if eq.on { 2 } else { 1 }, eq.low as u8, eq.mid as u8, eq.high as u8];
                self.eq = Some(eq);
                Some(vec![p])
            }
            "cycle" => {
                let v: u8 = arg.parse::<u8>().ok()? & 0x0f;
                if v.count_ones() < 2 { return None } // the stem needs at least two modes
                self.cycle = Some(v as i32);
                Some(vec![control(C_CYCLE, [v, 0, 0, 0])])
            }
            "ca" => set(C_CA, &mut self.conversation),
            "advol" => set(C_ADVOL, &mut self.adaptive_volume),
            "offoption" => set(C_OFF_OPTION, &mut self.off_option),
            "onebud" => set(C_ONE_BUD, &mut self.one_bud),
            "swipe" => set(C_SWIPE, &mut self.swipe),
            "eardetect" => set(C_EAR_DETECT, &mut self.ear_detect),
            "casetone" => set(C_CASE_TONE, &mut self.case_tone),
            "sleep" => set(C_SLEEP, &mut self.sleep_detect),
            "headtrack" => {
                let mut parts = arg.split_whitespace();
                match parts.next().unwrap_or("") {
                    "on" => {
                        let hz = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(25);
                        self.head_tracking = true;
                        self.head_last_emit = None;
                        Some(vec![headtrack_start(hz)])
                    }
                    "off" => {
                        self.head_tracking = false;
                        self.head_pose = None;
                        self.head_raw_quat = None;
                        self.head_zero_inv = None;
                        self.head_last_emit = None;
                        self.spatial_started_imu = false;
                        if self.spatial == "headtrack" {
                            self.spatial = "fixed".into();
                        }
                        Some(vec![HEADTRACK_STOP.to_vec()])
                    }
                    "recenter" => {
                        if let Some(raw_q) = self.head_raw_quat {
                            self.head_zero_inv = Some(quat_conj(raw_q));
                            let (gyro, accel) = self.head_pose.as_ref().map(|p| (p.gyro, p.accel)).unwrap_or((None, None));
                            self.head_pose = Some(build_head_pose(raw_q, self.head_zero_inv, gyro, accel));
                            Some(vec![])
                        } else {
                            None
                        }
                    }
                    _ => None,
                }
            }
            "spatial" => {
                let mut parts = arg.split_whitespace();
                match parts.next().unwrap_or("") {
                    "off" => {
                        self.spatial = "off".into();
                        if self.spatial_started_imu {
                            self.spatial_started_imu = false;
                            self.head_tracking = false;
                            self.head_pose = None;
                            self.head_raw_quat = None;
                            self.head_zero_inv = None;
                            self.head_last_emit = None;
                            Some(vec![HEADTRACK_STOP.to_vec()])
                        } else {
                            Some(vec![])
                        }
                    }
                    "fixed" => {
                        if !self.spatial_available { return None }
                        self.spatial = "fixed".into();
                        if self.spatial_started_imu {
                            self.spatial_started_imu = false;
                            self.head_tracking = false;
                            self.head_pose = None;
                            self.head_raw_quat = None;
                            self.head_zero_inv = None;
                            self.head_last_emit = None;
                            Some(vec![HEADTRACK_STOP.to_vec()])
                        } else {
                            Some(vec![])
                        }
                    }
                    "headtrack" => {
                        if !self.spatial_available { return None }
                        let hz = parts.next().and_then(|s| s.parse::<u32>().ok()).unwrap_or(25);
                        self.spatial = "headtrack".into();
                        if !self.head_tracking {
                            self.head_tracking = true;
                            self.spatial_started_imu = true;
                            self.head_last_emit = None;
                            Some(vec![headtrack_start(hz)])
                        } else {
                            Some(vec![])
                        }
                    }
                    _ => None,
                }
            }
            "rename" if !arg.is_empty() => {
                let name = arg.as_bytes();
                let mut p = vec![0x04, 0x00, 0x04, 0x00, 0x1a, 0x00, 0x01, name.len().min(255) as u8, 0x00];
                p.extend_from_slice(&name[..name.len().min(255)]);
                self.name = arg.to_string();
                Some(vec![p])
            }
            "raw" => Some(vec![unhex(arg)?]),
            "refresh" => Some(vec![unhex(NOTIFY)?]),
            _ => None,
        }
    }
}

async fn is_airpods(dev: &Device) -> (bool, String, String) {
    let want_addr = std::env::var("AIRPODS_ADDRESS").unwrap_or_default().to_uppercase();
    let name = clean_name(&dev.alias().await.unwrap_or_default());
    let modalias = dev.modalias().await.ok().flatten();
    let model = modalias.as_ref().filter(|m| m.vendor == APPLE).map(|m| format!("{:04x}", m.product));
    let has_aap = dev.uuids().await.ok().flatten().is_some_and(|us| us.iter().any(|u| u.to_string() == AAP_UUID));
    let hit = if !want_addr.is_empty() { dev.address().to_string() == want_addr }
        else { has_aap || model.as_deref().is_some_and(|p| p.starts_with("20")) || name.contains("AirPods") };
    (hit, name, model.unwrap_or_default())
}

async fn find_paired_airpods(adapter: &Adapter) -> Option<(Device, String, String)> {
    for addr in adapter.device_addresses().await.ok()? {
        let Ok(dev) = adapter.device(addr) else { continue };
        if !dev.is_paired().await.unwrap_or(false) { continue }
        let (hit, name, model) = is_airpods(&dev).await;
        if hit { return Some((dev, name, model)) }
    }
    None
}

async fn find_connected_device(adapter: &Adapter) -> Res<Option<(Device, String, String)>> {
    for addr in adapter.device_addresses().await? {
        let dev = adapter.device(addr)?;
        if !dev.is_connected().await? { continue }
        let (hit, name, model) = is_airpods(&dev).await;
        if hit { return Ok(Some((dev, name, model))) }
    }
    Ok(None)
}

async fn read_nearby_from(adapter: &Adapter, addr: Address) -> Option<Nearby> {
    let dev = adapter.device(addr).ok()?;
    let rssi = dev.rssi().await.ok().flatten().unwrap_or(-100);
    if rssi < -70 { return None }
    let mfg = dev.manufacturer_data().await.ok().flatten()?;
    let payload = mfg.get(&APPLE_U16)?;
    parse_apple_proximity(payload, rssi)
}

async fn scan_nearby(adapter: &Adapter) -> Option<Nearby> {
    let mut best: Option<Nearby> = None;
    for addr in adapter.device_addresses().await.ok()? {
        if let Some(nb) = read_nearby_from(adapter, addr).await {
            if best.as_ref().is_none_or(|b| nb.rssi > b.rssi) { best = Some(nb) }
        }
    }
    best
}

async fn handle_bt_cmd(adapter: &Adapter, line: &str) -> bool {
    match line.trim() {
        "connect" => {
            if let Some((dev, _, _)) = find_paired_airpods(adapter).await {
                let _ = dev.set_trusted(true).await;
                let _ = timeout(Duration::from_secs(12), dev.connect()).await;
            }
            true
        }
        "disconnect" => {
            if let Ok(Some((dev, _, _))) = find_connected_device(adapter).await {
                let _ = timeout(Duration::from_secs(6), dev.disconnect()).await;
            }
            true
        }
        _ => false,
    }
}

async fn next_line(input: &mut Input) -> String {
    match input.next_line().await { Ok(Some(l)) => l, _ => exit(0) }
}

async fn next_monitor_event(mon: &mut Option<MonitorHandle>) -> Option<MonitorEvent> {
    match mon {
        Some(h) => h.next().await,
        None => std::future::pending().await,
    }
}

async fn start_proximity_monitor(adapter: &Adapter) -> Option<(bluer::monitor::MonitorManager, MonitorHandle)> {
    let mm = adapter.monitor().await.ok()?;
    let mon = Monitor {
        monitor_type: Type::OrPatterns,
        rssi_low_threshold: Some(-75),
        rssi_high_threshold: Some(-65),
        rssi_low_timeout: Some(Duration::from_secs(5)),
        rssi_high_timeout: Some(Duration::from_secs(1)),
        rssi_sampling_period: Some(RssiSamplingPeriod::Period(Duration::from_secs(1))),
        patterns: Some(vec![Pattern::new(0xff, 0, &[0x4c, 0x00, 0x07, 0x19])]),
        ..Default::default()
    };
    let handle = mm.register(mon).await.ok()?;
    Some((mm, handle))
}

async fn run(
    adapter: &Adapter,
    sock: SeqPacket,
    st: &mut State,
    input: &mut Input,
    mon: &mut Option<MonitorHandle>,
    sofa_path: Option<&str>,
) -> Res<()> {
    let mut spatial_eng: Option<SpatialEngine> = None;
    let send = |p: Vec<u8>| {
        let sock = &sock;
        async move {
            if debug() { eprintln!("-> {}", hex(&p)) }
            sock.send(&p).await.map(|_| ())
        }
    };
    send(unhex(HANDSHAKE).unwrap()).await?;
    let mut buf = [0u8; 1024];
    let mut ready = false;
    // AirPods only push battery when asked; re-requesting notifications
    // makes them resend it (and ear/noise state) straight away.
    let mut poll = interval(Duration::from_secs(60));
    poll.tick().await;
    let mut ble_tick = interval(Duration::from_secs(4));
    ble_tick.tick().await;
    loop {
        tokio::select! {
            n = sock.recv(&mut buf) => {
                let n = n?;
                if n == 0 { return Ok(()) }
                let p = &buf[..n];
                if debug() { eprintln!("<- {}", hex(p)) }
                if p.starts_with(&[0x01, 0x00, 0x04, 0x00]) {
                    send(unhex(FEATURES).unwrap()).await?;
                } else if p.starts_with(&[0x04, 0x00, 0x04, 0x00, 0x2b, 0x00]) {
                    if !ready { ready = true; send(unhex(NOTIFY).unwrap()).await?; }
                } else if p == [0x00, 0x01, 0x00, 0x00] {
                    return Ok(()); // AirPods hung up (taken by another device)
                } else {
                    let changed = st.handle(p);
                    if st.spatial == "headtrack" {
                        if let (Some(eng), Some(pose)) = (spatial_eng.as_mut(), st.head_pose.as_ref()) {
                            let angles = spatial_speaker_angles([pose.qw, pose.qx, pose.qy, pose.qz]);
                            eng.update_angles(angles, false);
                        }
                    }
                    if changed {
                        st.emit();
                    }
                }
            }
            ev = next_monitor_event(mon) => {
                if let Some(MonitorEvent::DeviceFound(id)) = ev {
                    if let Some(nb) = read_nearby_from(adapter, id.device).await {
                        if st.update_nearby(Some(nb)) { st.emit() }
                    }
                }
            }
            _ = ble_tick.tick() => {
                if let Some(nb) = scan_nearby(adapter).await {
                    if st.update_nearby(Some(nb)) { st.emit() }
                } else if st.expire_nearby() {
                    st.emit();
                }
            }
            _ = poll.tick() => {
                if ready { send(unhex(NOTIFY).unwrap()).await?; }
            }
            line = next_line(input) => {
                let trimmed = line.trim();
                if handle_bt_cmd(adapter, trimmed).await { continue }
                // commands before the AirPods report their state would act on guesses
                if !ready || st.anc.is_none() { continue }
                let prev_spatial = st.spatial.clone();
                if let Some(packets) = st.command(trimmed) {
                    if st.spatial != prev_spatial {
                        match st.spatial.as_str() {
                            "off" => {
                                spatial_eng = None;
                            }
                            "fixed" | "headtrack" => {
                                if spatial_eng.is_none() {
                                    if let Some(path) = sofa_path {
                                        match SpatialEngine::start(path, &st.address).await {
                                            Ok(eng) => spatial_eng = Some(eng),
                                            Err(e) => {
                                                eprintln!("spatial: {e}");
                                                st.spatial = "off".into();
                                            }
                                        }
                                    } else {
                                        st.spatial = "off".into();
                                    }
                                }
                                if let Some(eng) = spatial_eng.as_mut() {
                                    if st.spatial == "fixed" {
                                        eng.update_angles(((VIRTUAL_FL_AZ_DEG, 0.0), (VIRTUAL_FR_AZ_DEG, 0.0)), true);
                                    } else if let Some(pose) = st.head_pose.as_ref() {
                                        let angles = spatial_speaker_angles([pose.qw, pose.qx, pose.qy, pose.qz]);
                                        eng.update_angles(angles, true);
                                    }
                                }
                            }
                            _ => {}
                        }
                    } else if trimmed == "headtrack recenter" && st.spatial == "headtrack" {
                        if let Some(eng) = spatial_eng.as_mut() {
                            eng.update_angles(((VIRTUAL_FL_AZ_DEG, 0.0), (VIRTUAL_FR_AZ_DEG, 0.0)), true);
                        }
                    }
                    st.emit();
                    for p in packets { send(p).await?; }
                }
            }
        }
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> Res<()> {
    let session = Session::new().await?;
    let adapter = session.default_adapter().await?;
    let mut input = BufReader::new(tokio::io::stdin()).lines();
    let (_mm, mut mon) = match start_proximity_monitor(&adapter).await {
        Some((mm, h)) => (Some(mm), Some(h)),
        None => (None, None),
    };

    let sofa_path = find_sofa_path();
    let spatial_available = sofa_path.is_some();

    let mut st = State {
        spatial: "off".into(),
        spatial_available,
        ..Default::default()
    };
    if let Some((dev, name, _)) = find_paired_airpods(&adapter).await {
        st.paired_address = dev.address().to_string();
        st.paired_name = name;
    }
    st.emit();

    loop {
        if let Some((dev, name, _)) = find_paired_airpods(&adapter).await {
            let addr_s = dev.address().to_string();
            if st.paired_address != addr_s || st.paired_name != name {
                st.paired_address = addr_s;
                st.paired_name = name;
                st.emit();
            }
        }
        let found = match find_connected_device(&adapter).await {
            Ok(Some(f)) => Some(f),
            Ok(None) => None,
            Err(e) => { eprintln!("scan: {e}"); None }
        };
        let Some((dev, name, model)) = found else {
            // Wait up to 3s while still handling BLE proximity & connect commands
            tokio::select! {
                _ = sleep(Duration::from_secs(3)) => {
                    if let Some(nb) = scan_nearby(&adapter).await {
                        if st.update_nearby(Some(nb)) { st.emit() }
                    } else if st.expire_nearby() {
                        st.emit();
                    }
                }
                ev = next_monitor_event(&mut mon) => {
                    if let Some(MonitorEvent::DeviceFound(id)) = ev {
                        if let Some(nb) = read_nearby_from(&adapter, id.device).await {
                            if st.update_nearby(Some(nb)) { st.emit() }
                        }
                    }
                }
                line = next_line(&mut input) => {
                    handle_bt_cmd(&adapter, &line).await;
                }
            }
            continue;
        };

        let addr = dev.address();
        let sock = match timeout(Duration::from_secs(10), SeqPacket::connect(SocketAddr::new(addr, AddressType::BrEdr, PSM))).await {
            Ok(Ok(s)) => s,
            Ok(Err(e)) => { eprintln!("connect {addr}: {e}"); sleep(Duration::from_secs(4)).await; continue }
            Err(_) => { eprintln!("connect {addr}: timed out"); sleep(Duration::from_secs(4)).await; continue }
        };
        let prev_nearby = st.nearby.clone();
        let prev_seen = st.nearby_seen;
        let paired_address = addr.to_string();
        let paired_name = name.clone();
        let model_name = friendly_model(&model, "");
        st = State {
            connected: true,
            name,
            address: addr.to_string(),
            model,
            model_name,
            spatial: "off".into(),
            spatial_available,
            nearby: prev_nearby.clone(),
            nearby_seen: prev_seen,
            case: prev_nearby.and_then(|n| n.case),
            paired_address,
            paired_name,
            ..Default::default()
        };
        st.emit();
        if let Err(e) = run(&adapter, sock, &mut st, &mut input, &mut mon, sofa_path.as_deref()).await { eprintln!("session: {e}") }
        let keep_addr = st.paired_address.clone();
        let keep_name = st.paired_name.clone();
        let keep_nearby = st.nearby.clone();
        let keep_seen = st.nearby_seen;
        st = State {
            spatial: "off".into(),
            spatial_available,
            paired_address: keep_addr,
            paired_name: keep_name,
            nearby: keep_nearby,
            nearby_seen: keep_seen,
            ..Default::default()
        };
        st.emit();
        sleep(Duration::from_secs(2)).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn headtrack_start_stop_packets_match_aap_spec() {
        let mut st = State::default();
        assert!(!st.head_tracking);
        let pkts = st.command("headtrack on").expect("headtrack on");
        assert!(st.head_tracking);
        assert_eq!(
            hex(&pkts[0]),
            "04000400170000001000100008a102420b080e10021a0501409c0000"
        );

        let pkts_50 = st.command("headtrack on 50").expect("headtrack on 50");
        assert_eq!(
            hex(&pkts_50[0]),
            "04000400170000001000100008a102420b080e10021a0501204e0000"
        );

        let stop = st.command("headtrack off").expect("headtrack off");
        assert!(!st.head_tracking);
        assert!(st.head_pose.is_none());
        assert_eq!(
            hex(&stop[0]),
            "040004001700000010001100087e1002420b084e10021a050100000000"
        );
    }

    #[test]
    fn headtrack_parses_sensordatawx_58_byte_protobuf_block() {
        // Build a synthetic 58-byte devmotion6 block representing ~90 deg yaw (qz = sin(45 deg))
        let mut block = [0u8; 58];
        let qz_q15 = (std::f32::consts::FRAC_1_SQRT_2 * 32768.0).round() as i16;
        block[20..22].copy_from_slice(&0i16.to_le_bytes()); // qx
        block[22..24].copy_from_slice(&0i16.to_le_bytes()); // qy
        block[24..26].copy_from_slice(&qz_q15.to_le_bytes()); // qz
        block[26..28].copy_from_slice(&100i16.to_le_bytes()); // gyro x = 12.2 deg/s
        block[38..40].copy_from_slice(&1000i16.to_le_bytes()); // accel x = 1.0 g

        // Wrap in protobuf: outer field 8 (0x42) -> inner field 3 (0x1a, len 59 = 0x3b, prefix 0x01 + 58-byte block)
        let mut inner = vec![0x08, 0x0e, 0x1a, 59, 0x01];
        inner.extend_from_slice(&block);
        let mut pb = vec![0x08, 0x01, 0x42, inner.len() as u8];
        pb.extend_from_slice(&inner);

        let mut pkt = vec![0x04, 0x00, 0x04, 0x00, 0x17, 0x00, 0x00, 0x00, 0x10, 0x00];
        pkt.extend_from_slice(&(pb.len() as u16).to_le_bytes());
        pkt.extend_from_slice(&pb);

        // Ignored while head_tracking is false (default)
        let mut st = State::default();
        assert!(!st.handle(&pkt));
        assert!(st.head_pose.is_none());

        // Parsed once explicitly enabled
        st.command("headtrack on");
        assert!(st.handle(&pkt));
        let pose = st.head_pose.as_ref().expect("head_pose populated");
        assert!((pose.yaw - 90.0).abs() < 0.5, "yaw={}", pose.yaw);
        assert!(pose.pitch.abs() < 0.5, "pitch={}", pose.pitch);
        assert!(pose.roll.abs() < 0.5, "roll={}", pose.roll);
        assert_eq!(pose.gyro, Some([12.2, 0.0, 0.0]));
        assert_eq!(pose.accel, Some([1.0, 0.0, 0.0]));

        // Recenter zeros orientation cleanly
        let rec = st.command("headtrack recenter").expect("recenter");
        assert!(rec.is_empty());
        let zeroed = st.head_pose.as_ref().expect("zeroed pose");
        assert!(zeroed.yaw.abs() < 0.1);
        assert!(zeroed.pitch.abs() < 0.1);
        assert!(zeroed.roll.abs() < 0.1);
    }

    #[test]
    fn headtrack_parses_classic_librepods_0x17_fallback() {
        let mut pkt = vec![0u8; 72];
        pkt[..6].copy_from_slice(&[0x04, 0x00, 0x04, 0x00, 0x17, 0x00]);
        pkt[8] = 0x10;
        // o2 = 8000, o3 = 8000 -> pitch = (8000/32000)*180 = 45.0 deg, yaw = 0.0 deg
        pkt[45..47].copy_from_slice(&8000i16.to_le_bytes());
        pkt[47..49].copy_from_slice(&8000i16.to_le_bytes());

        let mut st = State::default();
        st.command("headtrack on");
        assert!(st.handle(&pkt));
        let pose = st.head_pose.as_ref().expect("classic pose");
        assert!((pose.pitch - 45.0).abs() < 0.5, "pitch={}", pose.pitch);
        assert!(pose.yaw.abs() < 0.5, "yaw={}", pose.yaw);
    }

    #[test]
    fn spatial_speaker_projection_tracks_3dof_head_rotation() {
        // Identity head orientation -> FL at +30 deg, FR at -30 deg, 0 deg elevation
        let ((fl_az, fl_el), (fr_az, fr_el)) = spatial_speaker_angles([1.0, 0.0, 0.0, 0.0]);
        assert!((fl_az - 30.0).abs() < 0.2, "fl_az={fl_az}");
        assert!(fl_el.abs() < 0.2, "fl_el={fl_el}");
        assert!((fr_az - (-30.0)).abs() < 0.2, "fr_az={fr_az}");
        assert!(fr_el.abs() < 0.2, "fr_el={fr_el}");

        // Head turns LEFT by +90 deg (+Z yaw) -> screen-fixed speakers shift RIGHT by -90 deg
        let q_left = euler_deg_to_quat(90.0, 0.0, 0.0);
        let ((fl_az, _), (fr_az, _)) = spatial_speaker_angles(q_left);
        assert!((fl_az - (-60.0)).abs() < 0.5, "fl_az={fl_az}");
        assert!((fr_az - (-120.0)).abs() < 0.5, "fr_az={fr_az}");

        // Head pitches DOWN by +30 deg (+Y pitch in aerospace ZYX -> +Z nose down, +X tilts up)
        // Verify symmetric elevation shift on both speakers
        let q_pitch = euler_deg_to_quat(0.0, 30.0, 0.0);
        let ((_, fl_el), (_, fr_el)) = spatial_speaker_angles(q_pitch);
        assert!((fl_el - fr_el).abs() < 0.2, "fl_el={fl_el} fr_el={fr_el}");
        assert!(fl_el.abs() > 20.0, "expected strong elevation shift, got {fl_el}");
    }

    #[test]
    fn spatial_commands_toggle_modes_and_imu_cleanly() {
        let mut st = State {
            spatial: "off".into(),
            spatial_available: true,
            ..Default::default()
        };

        // Fixed mode requires zero IMU traffic
        let pkts = st.command("spatial fixed").expect("spatial fixed");
        assert_eq!(st.spatial, "fixed");
        assert!(!st.head_tracking);
        assert!(pkts.is_empty());

        // Head-tracked mode starts AAP 0x17 IMU automatically
        let pkts = st.command("spatial headtrack 25").expect("spatial headtrack");
        assert_eq!(st.spatial, "headtrack");
        assert!(st.head_tracking);
        assert_eq!(pkts.len(), 1);
        assert_eq!(
            hex(&pkts[0]),
            "04000400170000001000100008a102420b080e10021a0501409c0000"
        );

        // Turning spatial off stops the IMU it started
        let stop = st.command("spatial off").expect("spatial off");
        assert_eq!(st.spatial, "off");
        assert!(!st.head_tracking);
        assert_eq!(stop.len(), 1);
        assert_eq!(
            hex(&stop[0]),
            "040004001700000010001100087e1002420b084e10021a050100000000"
        );
    }

    #[test]
    fn spatial_conf_renders_valid_sofa_graph() {
        let conf = build_spatial_conf("/etc/airpods/MIT_KEMAR_normal_pinna.sofa", Some("bluez_output.AA_BB_CC.1"));
        assert!(conf.contains("type   = sofa"));
        assert!(conf.contains("label  = spatializer"));
        assert!(conf.contains("MIT_KEMAR_normal_pinna.sofa"));
        assert!(conf.contains("target.object = \"bluez_output.AA_BB_CC.1\""));
        assert!(conf.contains("node.name        = \"airpods.spatial.in\""));
    }
}
