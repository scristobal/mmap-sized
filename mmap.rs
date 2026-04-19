//! Standalone mmap demo. Build: `rustc -O mmap.rs -o mmap_rs`
//! Run:   `./mmap_rs <path>`   — prints length and first 64 bytes as hex.

use std::env;
use std::ffi::c_void;
use std::fs::File;
use std::io;
use std::os::fd::AsRawFd;
use std::slice;

const PROT_READ: i32 = 0x1;
const MAP_PRIVATE: i32 = 0x02;
const MAP_FAILED: *mut c_void = !0usize as *mut c_void;

extern "C" {
    fn mmap(
        addr: *mut c_void,
        len: usize,
        prot: i32,
        flags: i32,
        fd: i32,
        offset: i64,
    ) -> *mut c_void;
    fn munmap(addr: *mut c_void, len: usize) -> i32;
}

struct Mmap {
    ptr: *mut c_void,
    len: usize,
}

impl Mmap {
    fn open(file: &File) -> io::Result<Self> {
        let len = file.metadata()?.len() as usize;
        if len == 0 {
            return Err(io::Error::other("cannot mmap an empty file"));
        }
        let ptr = unsafe {
            mmap(
                std::ptr::null_mut(),
                len,
                PROT_READ,
                MAP_PRIVATE,
                file.as_raw_fd(),
                0,
            )
        };
        if ptr == MAP_FAILED {
            return Err(io::Error::last_os_error());
        }
        Ok(Self { ptr, len })
    }

    fn as_slice(&self) -> &[u8] {
        unsafe { slice::from_raw_parts(self.ptr as *const u8, self.len) }
    }
}

impl Drop for Mmap {
    fn drop(&mut self) {
        unsafe { munmap(self.ptr, self.len) };
    }
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: mmap <path>");
    let file = File::open(&path)?;
    let map = Mmap::open(&file)?;
    let bytes = map.as_slice();

    println!("{}: {} bytes", path, bytes.len());
    let preview = &bytes[..bytes.len().min(64)];
    for (i, b) in preview.iter().enumerate() {
        if i % 16 == 0 && i != 0 {
            println!();
        }
        print!("{:02x} ", b);
    }
    println!();
    Ok(())
}
