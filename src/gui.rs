//! Narrow C boundary. The Qt object lives until after all Rust workers have
//! joined. Qt copies event bytes immediately and schedules delivery on its
//! own GUI thread. Only that GUI thread calls the host hooks.
use crate::{config, controller::Controller, updates};
use anyhow::{Result, ensure};
use std::{
    ffi::{c_char, c_int, c_void},
    path::PathBuf,
    slice,
};

type Receiver = unsafe extern "C" fn(*mut c_void, *const u8, usize);

#[repr(C)]
struct Hooks {
    user: *mut c_void,
    start: extern "C" fn(*mut c_void, *mut c_void, Receiver),
    send: extern "C" fn(*mut c_void, *const u8, usize),
    stop: extern "C" fn(*mut c_void),
    restart: extern "C" fn(*mut c_void) -> bool,
}

struct Host {
    dir: PathBuf,
    files: Vec<PathBuf>,
    controller: Option<Controller>,
    session: Option<std::fs::File>,
    restart: Option<updates::Restart>,
}

extern "C" fn start(user: *mut c_void, receiver: *mut c_void, post: Receiver) {
    let host = unsafe { &mut *user.cast::<Host>() };
    let target = receiver as usize;
    host.controller = Some(Controller::new(
        host.dir.clone(),
        std::mem::take(&mut host.files),
        Box::new(move |v| {
            if let Ok(data) = serde_json::to_vec(&v) {
                unsafe {
                    post(target as *mut c_void, data.as_ptr(), data.len());
                }
            }
        }),
    ));
}

extern "C" fn send(user: *mut c_void, data: *const u8, len: usize) {
    let host = unsafe { &*user.cast::<Host>() };
    let raw = unsafe { slice::from_raw_parts(data, len) };
    if let Some(c) = &host.controller
        && let Ok(s) = std::str::from_utf8(raw)
    {
        c.send(s.to_owned());
    }
}

extern "C" fn stop(user: *mut c_void) {
    let host = unsafe { &mut *user.cast::<Host>() };
    host.controller.take();
}

extern "C" fn restart(user: *mut c_void) -> bool {
    let host = unsafe { &mut *user.cast::<Host>() };
    if let Some(session) = &host.session
        && let Ok(restart) = updates::Restart::prepare(session)
    {
        host.restart = Some(restart);
        return true;
    }
    false
}

unsafe extern "C" {
    fn gen_tracks_open(
        argc: c_int,
        argv: *mut *mut c_char,
        hooks: Hooks,
        version: *const c_char,
    ) -> c_int;
}

pub fn open(files: Vec<PathBuf>) -> Result<()> {
    let session = updates::launch();
    let mut host = Host {
        dir: config::data_dir()?,
        files,
        controller: None,
        session,
        restart: None,
    };
    let hooks = Hooks {
        user: (&raw mut host).cast(),
        start,
        send,
        stop,
        restart,
    };
    let mut arg = b"gen-tracks\0".to_vec();
    let mut argv = [arg.as_mut_ptr().cast(), std::ptr::null_mut()];
    let version = concat!(env!("GT_DISPLAY_VERSION"), "\0");
    let code = unsafe { gen_tracks_open(1, argv.as_mut_ptr(), hooks, version.as_ptr().cast()) };
    ensure!(code == 0, "The desktop window could not be opened.");
    if let Some(restart) = host.restart {
        return restart.reopen();
    }
    Ok(())
}
