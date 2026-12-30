//! Komorebi's AF_UNIX request socket and newline-delimited named pipe.
//! All blocking waits are on workers. Only the reader closes its pipe.
use crate::win;
use serde_json::{json, Value};
use std::{
    os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle},
    path::{Path, PathBuf},
    ptr::null,
    sync::Arc,
    thread,
    time::Instant,
};
use windows_sys::Win32::{
    Foundation::*,
    Networking::WinSock::*,
    Storage::FileSystem::*,
    System::{Pipes::*, Threading::*, IO::*},
};

pub fn endpoint() -> PathBuf {
    PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap_or_default())
        .join("komorebi/komorebi.sock")
}
fn address(path: &Path) -> Option<SOCKADDR_UN> {
    let buf = path.to_str()?.as_bytes();
    let mut addr = SOCKADDR_UN {
        sun_family: AF_UNIX,
        ..Default::default()
    };
    if buf.len() >= addr.sun_path.len() || buf.contains(&0) {
        return None;
    }
    for (slot, &v) in addr.sun_path.iter_mut().zip(buf) {
        *slot = v as i8
    }
    Some(addr)
}
struct Stream(SOCKET);
impl Stream {
    fn new(ms: i32) -> Option<Self> {
        unsafe {
            if WSAStartup(0x0202, &mut WSADATA::default()) != 0 {
                return None;
            }
            let s = socket(AF_UNIX as _, SOCK_STREAM, 0);
            if s == INVALID_SOCKET {
                WSACleanup();
                return None;
            }
            let stream = Self(s);
            for opt in [SO_RCVTIMEO, SO_SNDTIMEO] {
                if setsockopt(s, SOL_SOCKET, opt, (&ms as *const i32).cast(), 4) != 0 {
                    return None;
                }
            }
            Some(stream)
        }
    }
}
impl Drop for Stream {
    fn drop(&mut self) {
        unsafe {
            closesocket(self.0);
            WSACleanup();
        }
    }
}
// One deadline for connect, send and every fragment of a reply. A per-recv
// timeout can be extended indefinitely by a peer sending partial JSON.
fn ready(s: SOCKET, write: bool, deadline: Instant) -> bool {
    let Some(left) = deadline.checked_duration_since(Instant::now()) else {
        return false;
    };
    let mut set = FD_SET {
        fd_count: 1,
        ..Default::default()
    };
    set.fd_array[0] = s;
    let mut errors = set;
    let timeout = TIMEVAL {
        tv_sec: left.as_secs() as i32,
        tv_usec: left.subsec_micros() as i32,
    };
    let none = std::ptr::null_mut();
    let (read, send) = if write {
        (none, &mut set as *mut _)
    } else {
        (&mut set as *mut _, none)
    };
    unsafe {
        select(0, read, send, &mut errors, &timeout) > 0
            && set.fd_count == 1
            && errors.fd_count == 0
    }
}
fn exchange(path: &Path, request: &Value, reply: bool, timeout: i32) -> Option<Value> {
    let addr = address(path)?;
    let deadline = Instant::now() + std::time::Duration::from_millis(timeout.try_into().ok()?);
    let stream = Stream::new(timeout)?;
    let s = stream.0;
    unsafe {
        let mut nonblocking = 1;
        if ioctlsocket(s, FIONBIO, &mut nonblocking) != 0 {
            return None;
        }
        if connect(
            s,
            (&addr as *const SOCKADDR_UN).cast(),
            size_of::<SOCKADDR_UN>() as _,
        ) != 0
            && (WSAGetLastError() != WSAEWOULDBLOCK || !ready(s, true, deadline))
        {
            return None;
        }
        let bytes = serde_json::to_vec(request).ok()?;
        let mut rest = &bytes[..];
        while !rest.is_empty() {
            let n = send(s, rest.as_ptr(), rest.len() as _, 0);
            if n == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK && ready(s, true, deadline)
            {
                continue;
            }
            if n <= 0 {
                return None;
            }
            rest = &rest[n as usize..];
        }
        if !reply {
            return Some(Value::Null);
        }
        shutdown(s, SD_SEND);
        let mut data = vec![];
        let mut buf = [0; 8192];
        while Instant::now() < deadline {
            let n = recv(s, buf.as_mut_ptr(), buf.len() as _, 0);
            if n == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK && ready(s, false, deadline)
            {
                continue;
            }
            if n < 0 {
                return None;
            }
            if n == 0 {
                return serde_json::from_slice(&data).ok();
            }
            data.extend_from_slice(&buf[..n as usize]);
            // Komorebi writes exactly one JSON object (State or positions)
            // or boolean (move). Do not wait for post-command work and EOF.
            // Partial nested objects cannot pass the full JSON parse.
            if matches!(data.last(), Some(b'}' | b'e')) {
                if let Ok(value) = serde_json::from_slice::<Value>(&data) {
                    if value.is_object() || value.is_boolean() {
                        return Some(value);
                    }
                }
            }
        }
        None
    }
}
pub fn request(v: &Value, reply: bool, ms: i32) -> Option<Value> {
    #[cfg(feature = "ui-tests")]
    if std::env::var_os("PONIE_TEST_OUTPUT").is_some() {
        eprintln!("Fixture IPC {}", v["type"]);
        if v["type"] == "FocusWorkspacePreviewChecked" && v["content"][1] == 0 {
            return Some(json!({}));
        }
        if v["type"] == "FocusWorkspacePreview" {
            return Some(json!({(v["content"][1].to_string()):20}));
        }
        if v["type"] == "MoveWorkspacePreview" {
            return Some(json!(
                v["content"][0] == 0
                    && v["content"][1] == 1
                    && v["content"][3] == std::process::id()
            ));
        }
        let dir = PathBuf::from(std::env::var_os("PONIE_TEST_OUTPUT")?);
        let path = match v["type"].as_str()? {
            "State" => dir.join("state.json"),
            "GlobalState" => dir.join("global-state.json"),
            "GenerateStaticConfig" => dir.join("defaults.json"),
            "PonieLayout" | "PonieWorkspaceColumns" if dir.join("global-state.json").is_file() => {
                eprintln!("Fixture command {v}");
                return Some(json!(true));
            }
            _ if !reply && dir.join("global-state.json").is_file() => {
                eprintln!("Fixture command {v}");
                return Some(Value::Null);
            }
            _ => return None,
        };
        return serde_json::from_slice(&std::fs::read(path).ok()?).ok();
    }
    exchange(&endpoint(), v, reply, ms)
}
fn owned(h: HANDLE) -> Option<OwnedHandle> {
    if h.is_null() || h == INVALID_HANDLE_VALUE {
        None
    } else {
        Some(unsafe { OwnedHandle::from_raw_handle(h) })
    }
}
fn event() -> Option<OwnedHandle> {
    owned(unsafe { CreateEventW(null(), 1, 0, null()) })
}
fn wait(stop: &OwnedHandle, ms: u32) -> bool {
    unsafe { WaitForSingleObject(stop.as_raw_handle(), ms) != WAIT_TIMEOUT }
}

// The buffer and OVERLAPPED stay live through cancellation and completion.
fn transfer(
    pipe: &OwnedHandle,
    stop: &OwnedHandle,
    ready: &OwnedHandle,
    buf: Option<&mut [u8]>,
) -> Option<usize> {
    unsafe {
        let h = pipe.as_raw_handle();
        let mut op = OVERLAPPED {
            hEvent: ready.as_raw_handle(),
            ..Default::default()
        };
        ResetEvent(op.hEvent);
        let mut n = 0;
        let connecting = buf.is_none();
        let ok = if let Some(buf) = buf {
            ReadFile(h, buf.as_mut_ptr(), buf.len() as _, &mut n, &mut op)
        } else {
            ConnectNamedPipe(h, &mut op)
        };
        if ok != 0 {
            return Some(n as usize);
        }
        match GetLastError() {
            ERROR_PIPE_CONNECTED if connecting => return Some(0),
            ERROR_IO_PENDING => (),
            _ => return None,
        }
        let handles = [stop.as_raw_handle(), op.hEvent];
        if WaitForMultipleObjects(
            2,
            handles.as_ptr(),
            0,
            if connecting { 1500 } else { INFINITE },
        ) != WAIT_OBJECT_0 + 1
        {
            CancelIoEx(h, &op);
            GetOverlappedResult(h, &op, &mut n, 1);
            return None;
        }
        (GetOverlappedResult(h, &op, &mut n, 0) != 0).then_some(n as usize)
    }
}
#[derive(Default)]
struct Lines(Vec<u8>);
impl Lines {
    fn push(&mut self, chunk: &[u8], accept: &mut impl FnMut(Value)) {
        self.0.extend_from_slice(chunk);
        let mut consumed = 0;
        for (i, &byte) in self.0.iter().enumerate() {
            if byte != b'\n' {
                continue;
            }
            if let Ok(mut v) = serde_json::from_slice::<Value>(&self.0[consumed..i]) {
                if v["state"].is_object() {
                    accept(v["state"].take())
                }
            }
            consumed = i + 1;
        }
        if consumed > 0 {
            self.0.drain(..consumed);
        }
    }
}
pub struct Subscriber {
    stop: Arc<OwnedHandle>,
    task: Option<thread::JoinHandle<()>>,
}
impl Subscriber {
    pub fn start(accept: impl FnMut(Value, bool) + Send + 'static) -> Option<Self> {
        Self::listen(
            endpoint(),
            format!("ponieshell-wm-{}", std::process::id()),
            accept,
        )
    }
    fn listen(
        path: PathBuf,
        name: String,
        mut accept: impl FnMut(Value, bool) + Send + 'static,
    ) -> Option<Self> {
        let stop = Arc::new(event()?);
        let quit = stop.clone();
        let ready = event()?;
        let task = thread::Builder::new()
            .name("KomorebiPipe".into())
            .spawn(move || {
                let dest = win::wide(&format!(r"\\.\pipe\{name}"));
                let mut buf = vec![0; 65536];
                let startup = Instant::now();
                let mut first = true;
                let mut subscribed = false;
                let mut offline = false;
                while !wait(&quit, 0) {
                    let mut retry = 1500;
                    {
                        let pipe = owned(unsafe {
                            CreateNamedPipeW(
                                dest.as_ptr(),
                                PIPE_ACCESS_INBOUND | FILE_FLAG_OVERLAPPED,
                                PIPE_TYPE_BYTE
                                    | PIPE_READMODE_BYTE
                                    | PIPE_WAIT
                                    | PIPE_REJECT_REMOTE_CLIENTS,
                                1,
                                65536,
                                65536,
                                0,
                                null(),
                            )
                        });
                        if let Some(pipe) = pipe {
                            if exchange(
                                &path,
                                &json!({"type":"AddSubscriberPipe","content":name}),
                                false,
                                1200,
                            )
                            .is_none()
                            {
                                retry = if first && startup.elapsed().as_secs() < 3 {
                                    100
                                } else {
                                    2000
                                }
                            } else {
                                subscribed = true;
                                if transfer(&pipe, &quit, &ready, None).is_some() && !wait(&quit, 0)
                                {
                                    crate::config::diagnostic("komorebi connected");
                                    offline = false;
                                    first = false;
                                    // Even if the initial query times out, the first
                                    // pipe notification begins a fresh WM session.
                                    let mut initial = true;
                                    let mut deliver = |state| accept(state, std::mem::take(&mut initial));
                                    if let Some(state) = exchange(
                                        &path,
                                        &json!({"type":"State","content":null}),
                                        true,
                                        1000,
                                    ) {
                                        deliver(state)
                                    }
                                    let mut lines = Lines::default();
                                    while !wait(&quit, 0) {
                                        let Some(n) =
                                            transfer(&pipe, &quit, &ready, Some(&mut buf))
                                        else {
                                            break;
                                        };
                                        if n == 0 {
                                            break;
                                        }
                                        lines.push(&buf[..n], &mut deliver);
                                    }
                                }
                            }
                        }
                    }
                    if !offline && !wait(&quit, 0) {
                        crate::config::diagnostic("komorebi unavailable, retrying");
                        offline = true;
                    }
                    if wait(&quit, retry) {
                        break;
                    }
                }
                if subscribed {
                    exchange(
                        &path,
                        &json!({"type":"RemoveSubscriberPipe","content":name}),
                        false,
                        300,
                    );
                }
            })
            .ok()?;
        Some(Self {
            stop,
            task: Some(task),
        })
    }
}
impl Drop for Subscriber {
    fn drop(&mut self) {
        unsafe {
            SetEvent(self.stop.as_raw_handle());
        }
        if let Some(t) = self.task.take() {
            let _ = t.join();
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use std::ptr::null_mut;
    use std::{io::Write, sync::mpsc, time::Duration};
    #[test]
    fn split_messages() {
        let mut lines = Lines::default();
        let mut states = vec![];
        for b in "bad\n{}\n{\"state\":{\"n\":\"ế\"}}\r\n{\"state\":{}}\n".as_bytes() {
            lines.push(&[*b], &mut |v| states.push(v));
        }
        assert_eq!(states, [json!({"n":"ế"}), json!({})]);
        assert!(lines.0.is_empty());
    }
    #[test]
    fn missing_socket_and_stop() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("missing.sock");
        assert!(exchange(&path, &json!({"type":"State"}), true, 200).is_none());
        let sub = Subscriber::listen(
            path,
            format!("ponie-test-missing-{}", std::process::id()),
            |_, _| panic!(),
        )
        .unwrap();
        thread::sleep(Duration::from_millis(130));
        let t = Instant::now();
        drop(sub);
        assert!(t.elapsed() < Duration::from_secs(1));
    }
    #[test]
    fn fragmented_reply_completes_before_eof_and_stalled_reply_expires() {
        use std::os::windows::io::{AsRawSocket, FromRawSocket, OwnedSocket};
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("reply.sock");
        let addr = address(&path).unwrap();
        let server = Stream::new(2500).unwrap();
        unsafe {
            assert_eq!(
                bind(
                    server.0,
                    (&addr as *const SOCKADDR_UN).cast(),
                    size_of::<SOCKADDR_UN>() as _
                ),
                0
            );
            assert_eq!(listen(server.0, 4), 0);
        }
        for complete in [true, false] {
            let socket = path.clone();
            let client = thread::spawn(move || {
                exchange(
                    &socket,
                    &json!({"type":"State"}),
                    true,
                    if complete { 1500 } else { 150 },
                )
            });
            assert!(ready(
                server.0,
                false,
                Instant::now() + Duration::from_secs(2)
            ));
            unsafe {
                let peer = accept(server.0, null_mut(), null_mut());
                assert_ne!(peer, INVALID_SOCKET);
                let peer = OwnedSocket::from_raw_socket(peer as _);
                let s = peer.as_raw_socket() as SOCKET;
                let mut request = [0; 128];
                assert!(recv(s, request.as_mut_ptr(), 128, 0) > 0);
                let start = br#"{"one":{"two":true}"#;
                assert_eq!(
                    send(s, start.as_ptr(), start.len() as _, 0),
                    start.len() as i32
                );
                thread::sleep(Duration::from_millis(15));
                if complete {
                    assert_eq!(send(s, b"}".as_ptr(), 1, 0), 1);
                    assert_eq!(client.join().unwrap(), Some(json!({"one":{"two":true}})));
                } else {
                    // Keep the server socket open and send whitespace faster
                    // than the receive timeout. No single recv should hang.
                    for _ in 0..30 {
                        if client.is_finished() {
                            break;
                        }
                        let _ = send(s, b" ".as_ptr(), 1, 0);
                        thread::sleep(Duration::from_millis(20));
                    }
                    assert!(client.is_finished());
                    assert_eq!(client.join().unwrap(), None);
                }
            }
        }
    }
    #[test]
    fn local_socket_pipe_disconnect_reconnect_and_shutdown() {
        // A private socket serves exactly the protocol used by our subscriber.
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("test.sock");
        let addr = address(&path).unwrap();
        let server = Stream::new(3000).unwrap();
        unsafe {
            assert_eq!(
                bind(
                    server.0,
                    (&addr as *const SOCKADDR_UN).cast(),
                    size_of::<SOCKADDR_UN>() as _
                ),
                0
            );
            assert_eq!(listen(server.0, 4), 0);
        }
        let name = format!("ponie-test-pipe-{}", std::process::id());
        let (tx, rx) = mpsc::channel();
        let sub = Subscriber::listen(path, name.clone(), move |v, first| tx.send((v, first)).unwrap()).unwrap();
        let next = |reply: Option<&[u8]>| unsafe {
            let mut set = FD_SET {
                fd_count: 1,
                ..Default::default()
            };
            set.fd_array[0] = server.0;
            assert_eq!(
                select(
                    0,
                    &mut set,
                    null_mut(),
                    null_mut(),
                    &TIMEVAL {
                        tv_sec: 5,
                        tv_usec: 0
                    }
                ),
                1
            );
            let client = accept(server.0, null_mut(), null_mut());
            assert_ne!(client, INVALID_SOCKET);
            let mut data = [0u8; 512];
            let n = recv(client, data.as_mut_ptr(), 512, 0);
            assert!(n > 0);
            if let Some(b) = reply {
                assert_eq!(send(client, b.as_ptr(), b.len() as _, 0), b.len() as i32);
                shutdown(client, SD_SEND);
            }
            closesocket(client);
            serde_json::from_slice::<Value>(&data[..n as usize]).unwrap()
        };
        let mut pipes = vec![];
        for i in 0..2 {
            assert_eq!(
                next(None),
                json!({"type":"AddSubscriberPipe","content":name})
            );
            let mut pipe = std::fs::OpenOptions::new()
                .write(true)
                .open(format!(r"\\.\pipe\{name}"))
                .unwrap();
            assert_eq!(next(Some(br#"{"initial":true}"#))["type"], "State");
            assert_eq!(
                rx.recv_timeout(Duration::from_secs(2)).unwrap(),
                (json!({"initial":true}), true)
            );
            writeln!(pipe, "{}", json!({"state":{"tick":i}})).unwrap();
            assert_eq!(
                rx.recv_timeout(Duration::from_secs(2)).unwrap(),
                (json!({"tick":i}), false)
            );
            if i == 1 {
                pipes.push(pipe)
            }
        }
        drop(sub);
        assert_eq!(
            next(None),
            json!({"type":"RemoveSubscriberPipe","content":name})
        );
    }
}
