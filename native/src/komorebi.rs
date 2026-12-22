//! backend/komorebi_wm.py, Wm.qml:131–168 (ponie-setup f311fd2).
use serde_json::{json, Value};
use std::time::{Duration, Instant};

fn elements(v: &Value) -> &[Value] {
    v["elements"].as_array().map_or(&[], Vec::as_slice)
}
fn index(v: &Value) -> i64 {
    v["focused"].as_i64().unwrap_or(0)
}
pub(crate) fn floating(ws: &Value) -> &[Value] {
    let v = &ws["floating_windows"];
    v.as_array().map_or_else(|| elements(v), Vec::as_slice)
}
#[derive(Debug, Clone, PartialEq)]
pub struct State {
    pub focused: i32,
    pub occupied: Vec<bool>,
    pub total: i32,
    pub tiled: bool,
    pub monitors: usize,
    pub protocol: u64,
    pub reserved: i32,
}
pub fn parse(data: &Value) -> State {
    let ring = &data["monitors"];
    let monitors = elements(ring);
    let mut state = State {
        focused: 1,
        occupied: vec![],
        total: 1,
        tiled: false,
        monitors: monitors.len(),
        protocol: data["ponie_protocol"].as_u64().unwrap_or_default(),
        reserved: 0,
    };
    let Some(m) = monitors
        .get(index(ring) as usize)
        .or_else(|| monitors.first())
    else {
        return state;
    };
    let ring = &m["workspaces"];
    let spaces = elements(ring);
    state.total = (spaces.len() as i32).max(1);
    state.focused = if spaces.is_empty() {
        index(ring) as i32
    } else {
        index(ring).clamp(0, spaces.len() as i64 - 1) as i32
    }
    .saturating_add(1);
    for (i, ws) in spaces.iter().enumerate() {
        let containers = !elements(&ws["containers"]).is_empty();
        let special = !ws["monocle_container"].is_null() || !ws["maximized_window"].is_null();
        // Reserved gaps are structural. They are neither occupied nor disposable.
        let pinned = state.protocol == 1 && ws["pinned"] == true;
        if pinned || (state.protocol == 1 && ws["reserved"] == true) {
            state.reserved = i as i32 + 1;
        }
        // niri keeps a named workspace even when its last window closes.
        // Komorebi's numeric preset names are only position labels.
        let named = ws["name"]
            .as_str()
            .is_some_and(|n| n.bytes().any(|c| !c.is_ascii_digit()));
        state
            .occupied
            .push(containers || special || !floating(ws).is_empty() || named || pinned);
        if i as i32 + 1 == state.focused {
            // Fullscreen-like modes still obscure desktop widgets, even on a floating workspace.
            state.tiled = special || (containers && ws["tile"] != false)
        }
    }
    state
}
impl State {
    pub fn needs_cleanup(&self) -> bool {
        let spare = self.spare().max(self.focused);
        self.occupied.iter().enumerate().any(|(i, &used)| {
            let number = i as i32 + 1;
            !used && number > self.reserved && number != self.focused && number != spare
        })
    }
    // niri keeps one empty workspace after the last occupied one. An empty
    // focused workspace must not create another one merely by being visited.
    pub fn spare(&self) -> i32 {
        self.occupied
            .iter()
            .rposition(|&b| b)
            .map_or(1, |n| n as i32 + 2)
    }
    pub fn reachable(&self) -> i32 {
        self.spare().max(self.focused).min(self.total)
    }
    pub fn max_ws(&self, min: i32) -> i32 {
        // Limit placeholders, not physical IDs. QML windows the visible button list.
        min.clamp(1, 20).max(self.focused).max(self.spare() - 1)
    }
    pub fn go(
        &self,
        target: &str,
        min: i32,
        last: &mut Option<Instant>,
        now: Instant,
    ) -> Option<Value> {
        let s = target.trim();
        if s.starts_with('e') {
            if (s == "e-1" && self.focused <= 1)
                || (s == "e+1" && self.focused >= self.reachable())
                || last.is_some_and(|t| now.duration_since(t) < Duration::from_millis(220))
            {
                return None;
            }
            *last = Some(now);
            return Some(
                json!({"type":"CycleFocusWorkspace","content":if s=="e+1"{"Next"}else{"Previous"}}),
            );
        }
        let n = s.parse::<i32>().ok()?;
        // A direct bar click can address a default slot not allocated yet.
        // Monitor::focus_workspace creates it. Wheel navigation stays bounded.
        (1..=self.max_ws(min).max(self.total))
            .contains(&n)
            .then(|| json!({"type":"FocusWorkspaceNumber","content":n-1}))
    }
}

pub fn focused_monitor(data: &Value) -> Option<(usize, &Value)> {
    let ring = &data["monitors"];
    let i = usize::try_from(index(ring)).ok()?;
    Some((i, elements(ring).get(i)?))
}

pub(crate) fn members(ws: &Value) -> impl Iterator<Item = &Value> {
    elements(&ws["containers"])
        .iter()
        .flat_map(|c| elements(&c["windows"]))
        .chain(floating(ws))
}

pub(crate) fn genshin(exe: &Value) -> bool {
    exe.as_str()
        .is_some_and(|exe| exe.eq_ignore_ascii_case("GenshinImpact.exe"))
}

pub(crate) fn gaming_workspace(spaces: &[Value]) -> Option<usize> {
    // Named workspaces survive CleanUpWorkspaces, their indices do not.
    spaces
        .iter()
        .position(|ws| ws["ponie_gaming"] == true && ws["tile"] == false)
}

pub fn game(data: &Value) -> Option<usize> {
    let (_, m) = focused_monitor(data)?;
    let ring = &m["workspaces"];
    let ws = elements(ring).get(index(ring) as usize)?;
    let w = members(ws).find(|w| w["class"] == "UnityWndClass" && genshin(&w["exe"]))?;
    Some(w["hwnd"].as_u64()? as usize)
}

// A change of workspace, cloak or transient dialog may hide the game from
// the focused workspace without ending the process. Never re-route on return.
#[cfg(test)]
pub fn newly_opened(
    last: &mut Option<(usize, u32)>,
    current: Option<(usize, u32)>,
) -> Option<(usize, u32)> {
    let key = current.filter(|&(id, pid)| id != 0 && pid != 0)?;
    (last.replace(key) != Some(key)).then_some(key)
}

// MoveWorkspacePreview addresses one window, unlike a command operating on
// whatever container happens to be focused when the WM handles the request.
pub fn isolation(data: &Value, id: usize) -> Option<(usize, usize)> {
    let (_, m) = focused_monitor(data)?;
    let ring = &m["workspaces"];
    let src = usize::try_from(index(ring)).ok()?;
    let ws = elements(ring).get(src)?;
    // The fullscreen hook can see only a class name for an elevated game.
    // Do not let that second path move it out of the named workspace.
    if let Some(gaming) = gaming_workspace(elements(ring)) {
        if gaming == src || game(data) == Some(id) {
            return None;
        }
    }
    if !ws["monocle_container"].is_null() || !ws["maximized_window"].is_null() {
        return None;
    }
    let mut here = false;
    let mut shared = false;
    for w in members(ws) {
        if w["hwnd"].as_u64()? as usize == id {
            here = true;
        } else {
            shared = true;
        }
    }
    if !here || (!shared && src != 0) {
        return None;
    }
    let dst = (parse(data).spare() - 1) as usize;
    (dst != src && dst < elements(ring).len()).then_some((src, dst))
}
pub fn overview_layout(monitor: &Value) -> Option<Vec<Vec<Value>>> {
    let screen = &monitor["size"];
    let left = screen["left"].as_i64()?;
    let top = screen["top"].as_i64()?;
    let mut spaces = vec![];
    for (idx, ws) in monitor["workspaces"]["elements"]
        .as_array()?
        .iter()
        .enumerate()
    {
        let mut tiles = vec![];
        let mut add = |w: &Value, focused: bool, rect: Option<&Value>, float: bool| {
            let r = rect
                .filter(|r| r.as_object().is_some_and(|o| !o.is_empty()))
                .unwrap_or(&w["rect"]);
            let width = r["right"].as_i64().unwrap_or_default();
            let height = r["bottom"].as_i64().unwrap_or_default();
            if width <= 0 || height <= 0 || !w["hwnd"].is_number() {
                return;
            }
            let cls = w["exe"]
                .as_str()
                .filter(|s| !s.is_empty())
                .or(w["class"].as_str())
                .unwrap_or_default();
            tiles.push(json!({"hwnd":w["hwnd"],"focused":focused,"ws":idx,"floating":float,
 "title":w["title"].as_str().unwrap_or_default(),"cls":cls,"x":r["left"].as_i64().unwrap_or_default()-left,
 "y":r["top"].as_i64().unwrap_or_default()-top,"w":width,"h":height}));
        };
        let floats = ws["layer"] == "Floating";
        let mono = &ws["monocle_container"];
        let single = mono.as_object().is_some_and(|m| !m.is_empty());
        let containers = &ws["containers"];
        if ws["maximized_window"]
            .as_object()
            .is_some_and(|m| !m.is_empty())
        {
            add(&ws["maximized_window"], true, None, false)
        } else {
            let stack = if single {
                std::slice::from_ref(mono)
            } else {
                elements(containers)
            };
            for (i, c) in stack.iter().enumerate() {
                let windows = &c["windows"];
                if let Some(w) = elements(windows).get(index(windows) as usize) {
                    let rect = if single {
                        None
                    } else {
                        ws["latest_layout"].get(i)
                    };
                    add(
                        w,
                        !floats && (single || index(containers) == i as i64),
                        rect,
                        false,
                    )
                }
            }
            for (i, w) in floating(ws).iter().enumerate() {
                let selected = ws["floating_windows"]
                    .get("focused")
                    .and_then(Value::as_u64)
                    == Some(i as u64);
                add(w, floats && selected, None, true)
            }
        }
        spaces.push(tiles)
    }
    Some(spaces)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rendering_and_clicks_share_the_configured_minimum() {
        let s = parse(&json!({"monitors":{"elements":[{"workspaces":{"elements":[{},{},{}]}}]}}));
        for min in [3, 4, 5, 6, 8, 10] {
            for n in 1..=s.max_ws(min) {
                assert_eq!(
                    s.go(&n.to_string(), min, &mut None, Instant::now())
                        .unwrap()["content"],
                    n - 1
                );
            }
            assert!(s
                .go(&(min + 1).to_string(), min, &mut None, Instant::now())
                .is_none());
        }
    }
    #[test]
    fn pin_gaps_are_not_cleanup_requests_and_focus_can_exceed_twenty() {
        for n in [9, 20] {
            let mut slots = vec![json!({"reserved":true}); n];
            slots[0]["pinned"] = json!(true);
            slots[n - 1]["pinned"] = json!(true);
            slots.push(json!({}));
            let mut data = json!({"ponie_protocol":1,"monitors":{"elements":[{"workspaces":{
                "focused":n, "elements":slots}}]}});
            let s = parse(&data);
            assert_eq!(s.reserved, n as i32);
            assert_eq!(s.max_ws(4), n as i32 + 1);
            assert!(!s.needs_cleanup());
            assert_eq!(s.spare(), n as i32 + 1);
            data["monitors"]["elements"][0]["workspaces"]["elements"]
                .as_array_mut()
                .unwrap()
                .push(json!({}));
            assert!(parse(&data).needs_cleanup());
            data["ponie_protocol"] = json!(0);
            assert_eq!(parse(&data).reserved, 0);
        }
    }
    #[test]
    fn floating_containers_count_as_occupied_but_do_not_hide_widgets() {
        let ws = json!({"tile":false,"containers":{"elements":[{}]}});
        let mut data = json!({"monitors":{"elements":[{"workspaces":{"elements":[ws]}}]}});
        let s = parse(&data);
        assert_eq!(s.occupied, [true]);
        assert!(!s.tiled);
        data["monitors"]["elements"][0]["workspaces"]["elements"][0]["maximized_window"] =
            json!({"hwnd":5});
        assert!(parse(&data).tiled);
    }
    #[test]
    fn cleanup_keeps_focus_named_and_one_spare() {
        let mut data = json!({"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":0,"elements":[{"name":"1"},{"name":"Music"},
            {"floating_windows":{"elements":[{"hwnd":42}]}},{}]}}]}});
        let state = parse(&data);
        assert_eq!(state.occupied, [false, true, true, false]);
        assert!(!state.needs_cleanup());
        data["monitors"]["elements"][0]["workspaces"]["focused"] = json!(2);
        assert!(parse(&data).needs_cleanup());
        data["monitors"]["elements"][0]["workspaces"]["elements"] = json!([{}, {}, {}]);
        assert!(parse(&data).needs_cleanup());
    }
    #[test]
    fn trailing_workspace_depends_on_windows_not_visits() {
        let mut s = State {
            protocol: 1,
            reserved: 0,
            focused: 1,
            total: 4,
            occupied: vec![true, false, false, false],
            tiled: true,
            monitors: 1,
        };
        assert_eq!(s.reachable(), 2);
        s.total = 2;
        assert_eq!(s.max_ws(4), 4);
        assert_eq!(
            s.go("4", 4, &mut None, Instant::now()).unwrap()["content"],
            3
        );
        assert!(s.go("5", 4, &mut None, Instant::now()).is_none());
        s.total = 4;
        s.focused = 2;
        assert!(s.go("e+1", 4, &mut None, Instant::now()).is_none());
        assert!(s.go("e-1", 4, &mut None, Instant::now()).is_some());
        s.occupied[1] = true;
        assert_eq!(s.reachable(), 3);
        s.occupied[3] = true;
        assert_eq!(s.spare(), 5);
        s.occupied = vec![true; 25];
        s.total = 26;
        assert_eq!(s.reachable(), 26);
        s.occupied.fill(false);
        assert_eq!(s.spare(), 1);
        assert_eq!(s.reachable(), 2);
    }
    #[test]
    fn separate_window_on_active_monitor_only() {
        let game_window = json!({"hwnd":17,"exe":"GenshinImpact.exe","class":"UnityWndClass"});
        let mut data = json!({"monitors":{"focused":0,"elements":[{"workspaces":{"focused":0,"elements":[
            {"containers":{"elements":[{"windows":{"elements":[{"hwnd":12,"exe":"browser.exe"}]}}]},
             "floating_windows":{"elements":[game_window]}}, {}, {"maximized_window":{"hwnd":19}}, {}
        ]}}]}});
        assert_eq!(game(&data), Some(17));
        assert_eq!(isolation(&data, 17), Some((0, 3)));
        assert_eq!(isolation(&data, 12), Some((0, 3)));
        assert_eq!(isolation(&data, 99), None);
        data["monitors"]["elements"][0]["workspaces"]["elements"][1] =
            json!({"name":"Gaming","tile":false,"ponie_gaming":true});
        assert_eq!(isolation(&data, 17), None);
        assert_eq!(isolation(&data, 12), Some((0, 3)));
        let ring = &mut data["monitors"]["elements"][0]["workspaces"];
        ring["elements"][1] = json!({"floating_windows":[game_window]});
        ring["focused"] = json!(1);
        assert_eq!(isolation(&data, 17), None);
        assert_eq!(isolation(&data, 12), None);
        data["monitors"]["focused"] = json!(1);
        assert_eq!(game(&data), None);
    }
    #[test]
    fn returning_to_game_does_not_relaunch_it() {
        let mut last = None;
        let game = Some((17, 20));
        assert_eq!(newly_opened(&mut last, game), game);
        for _ in 0..8 {
            assert_eq!(newly_opened(&mut last, None), None);
            assert_eq!(newly_opened(&mut last, Some((17, 0))), None);
            assert_eq!(newly_opened(&mut last, game), None);
        }
        assert_eq!(newly_opened(&mut last, Some((17, 21))), Some((17, 21)));
    }
    #[test]
    fn throttle() {
        let s = State {
            protocol: 1,
            reserved: 0,
            focused: 1,
            total: 4,
            tiled: false,
            occupied: vec![false, true],
            monitors: 1,
        };
        let t = Instant::now();
        let mut last = None;
        assert!(s.go("e-1", 4, &mut last, t).is_none());
        assert_eq!(s.go("e+1", 4, &mut last, t).unwrap()["content"], "Next");
        assert!(s
            .go("e+1", 4, &mut last, t + Duration::from_millis(219))
            .is_none());
        assert!(s
            .go("e+1", 4, &mut last, t + Duration::from_millis(220))
            .is_some());
        assert_eq!(s.go("4", 4, &mut last, t).unwrap()["content"], 3);
        assert!(s.go("5", 4, &mut last, t).is_none());
        assert_eq!(s.max_ws(1), 2);
        assert_eq!(s.max_ws(50), 20);
    }
}
