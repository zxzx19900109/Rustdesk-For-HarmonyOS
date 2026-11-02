// Stand-in for the WebRTC transport on builds compiled without hbb_common's `webrtc` feature.
//
// Why a stand-in rather than `#[cfg]` at every use: the feature is off because its transitive nix
// cannot compile for HarmonyOS (OHOS reports target_os = "linux" but its musl has no
// mq_open/aio_*/personality), and the code that *chooses* a transport -- rustdesk's
// `Client::_start_inner`, the ICE candidate bridge, the race that prefers P2P over relay -- is
// ~2,800 lines of connection logic that would otherwise have to be duplicated per platform. One
// inert type keeps that a single code path.
//
// The field is `Infallible`, so the type is uninhabited: `Stream::WebRTC` cannot be constructed
// here even by accident, and every constructor below returns Err. Nothing in this file pretends to
// carry traffic.

use bytes::{Bytes, BytesMut};
use std::io::Error;
use std::net::SocketAddr;
use tokio::sync::mpsc::UnboundedReceiver;

use crate::protobuf::Message;
use crate::sodiumoxide::crypto::secretbox::Key;
use crate::ResultType;

#[derive(Clone, Debug)]
pub struct WebRTCStream {
    #[allow(dead_code)]
    never: std::convert::Infallible,
}

impl WebRTCStream {
    pub fn has_turn_server() -> bool {
        false
    }

    /// Must NOT return an empty list.
    ///
    /// `src/common.rs::test_ipv6()` feeds this straight into `futures_util::future::select_ok()`,
    /// which asserts on an empty collection at construction. With `panic = 'abort'` in the release
    /// profile that assert kills the process, so returning `Vec::new()` here -- which looked right,
    /// because this type is supposed to be inert -- crashed the app on the first connection attempt
    /// that probed IPv6. Measured on device: SIGABRT on thread `frb_workerpool`, frame 11 of the
    /// backtrace is this assert, frame 12 is `test_ipv6`'s spawned task.
    ///
    /// These are plain hostnames, not WebRTC machinery: `stun_ipv6_test()` speaks STUN over its own
    /// UDP socket, so handing back the real list needs none of the transport this module replaces.
    /// Kept identical to `DEFAULT_ICE_SERVERS` in webrtc.rs (four networks, not four names: two
    /// anycast, two unicast, one on 443 for networks that drop other UDP ports); that static cannot
    /// be referenced because the file it lives in is not compiled without the `webrtc` feature.
    pub fn default_stun_servers() -> Vec<String> {
        [
            "stun.cloudflare.com:3478",
            "stun.l.google.com:19302",
            "stun.antisip.com:3478",
            "stun.nextcloud.com:443",
        ]
        .iter()
        .map(|s| s.to_string())
        .collect()
    }

    pub fn endpoint_declares_all_ice(_endpoint: &str) -> bool {
        false
    }

    pub async fn new(
        _remote_endpoint: &str,
        _force_relay: bool,
        _ms_timeout: u64,
    ) -> ResultType<Self> {
        Err(anyhow::anyhow!(
            "this build has no WebRTC; connect through the relay"
        ))
    }

    pub async fn get_local_endpoint(&self) -> ResultType<String> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub fn local_endpoint(&self) -> &str {
        ""
    }

    pub async fn set_remote_endpoint(&self, _endpoint: &str) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn local_dtls_fingerprint(&self) -> ResultType<String> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn remote_dtls_fingerprint(&self) -> ResultType<String> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn is_relayed(&self) -> Option<bool> {
        None
    }

    pub async fn is_remote_ipv6(&self) -> Option<bool> {
        None
    }

    pub fn take_local_ice_rx(&self) -> Option<UnboundedReceiver<String>> {
        None
    }

    pub async fn add_remote_ice_candidate(&self, _candidate_json: &str) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub fn session_key(&self) -> &str {
        ""
    }

    pub async fn wait_connected(&mut self, _ms: u64) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn close(&self) {}

    pub fn close_detached_with<T: Send + 'static>(&self, keep: T) {
        drop(keep);
    }

    pub fn close_detached(&self) {}

    pub fn set_raw(&mut self) {}

    pub fn set_max_packet_length(&mut self, _n: usize) {}

    pub fn local_addr(&self) -> SocketAddr {
        SocketAddr::from(([0, 0, 0, 0], 0))
    }

    pub fn set_send_timeout(&mut self, _ms: u64) {}

    pub fn rx_progress(&self) -> u64 {
        0
    }

    pub fn is_disconnected(&self) -> bool {
        true
    }

    pub fn set_key(&mut self, _key: Key) {}

    pub fn is_secured(&self) -> bool {
        false
    }

    pub async fn send(&mut self, _msg: &impl Message) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn send_raw(&mut self, _msg: Vec<u8>) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn send_bytes(&mut self, _bytes: Bytes) -> ResultType<()> {
        Err(anyhow::anyhow!("no WebRTC transport"))
    }

    pub async fn next(&mut self) -> Option<Result<BytesMut, Error>> {
        None
    }

    pub async fn next_timeout(&mut self, _ms: u64) -> Option<Result<BytesMut, Error>> {
        None
    }
}

/// Ends the `webrtc` feature's only non-transport use: deciding whether an address string means
/// "reach this peer over WebRTC". Without the feature the answer is always no, so callers take the
/// ordinary TCP path.
pub fn is_webrtc_endpoint(_endpoint: &str) -> bool {
    false
}
