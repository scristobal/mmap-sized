//! No-std mmap demo. Build via Makefile target `mmap_min`.
//! Links libc only; no Rust standard library, no formatting machinery.

#![no_std]
#![no_main]

use core::ffi::{c_char, c_int, c_void};
use core::panic::PanicInfo;
use core::slice;

const PROT_READ: i32 = 0x1;
const MAP_PRIVATE: i32 = 0x02;
const MAP_FAILED: *mut c_void = !0usize as *mut c_void;
const O_RDONLY: i32 = 0;
const SEEK_END: i32 = 2;
const STDOUT: i32 = 1;
const STDERR: i32 = 2;

#[link(name = "c")]
extern "C" {
    fn open(path: *const c_char, flags: i32) -> i32;
    fn close(fd: i32) -> i32;
    fn lseek(fd: i32, offset: i64, whence: i32) -> i64;
    fn mmap(addr: *mut c_void, len: usize, prot: i32, flags: i32, fd: i32, off: i64)
        -> *mut c_void;
    fn munmap(addr: *mut c_void, len: usize) -> i32;
    fn write(fd: i32, buf: *const c_void, count: usize) -> isize;
    fn abort() -> !;
}

#[panic_handler]
fn panic(_: &PanicInfo) -> ! {
    unsafe { abort() }
}

fn strlen(p: *const c_char) -> usize {
    let mut n = 0;
    unsafe {
        while *p.add(n) != 0 {
            n += 1;
        }
    }
    n
}

fn write_all(fd: i32, buf: &[u8]) {
    let mut done = 0;
    while done < buf.len() {
        let r = unsafe {
            write(fd, buf.as_ptr().add(done) as *const c_void, buf.len() - done)
        };
        if r <= 0 {
            unsafe { abort() }
        }
        done += r as usize;
    }
}

fn fmt_usize(mut n: usize, buf: &mut [u8; 20]) -> &[u8] {
    if n == 0 {
        buf[0] = b'0';
        return &buf[..1];
    }
    let mut i = buf.len();
    while n > 0 {
        i -= 1;
        buf[i] = b'0' + (n % 10) as u8;
        n /= 10;
    }
    &buf[i..]
}

#[no_mangle]
pub extern "C" fn main(argc: c_int, argv: *const *const c_char) -> c_int {
    if argc != 2 {
        write_all(STDERR, b"usage: mmap_min <path>\n");
        return 2;
    }
    let path = unsafe { *argv.add(1) };
    let fd = unsafe { open(path, O_RDONLY) };
    if fd < 0 {
        write_all(STDERR, b"open failed\n");
        return 1;
    }
    let len = unsafe { lseek(fd, 0, SEEK_END) };
    if len <= 0 {
        write_all(STDERR, b"lseek failed or empty file\n");
        unsafe { close(fd) };
        return 1;
    }
    let len = len as usize;
    let ptr = unsafe {
        mmap(core::ptr::null_mut(), len, PROT_READ, MAP_PRIVATE, fd, 0)
    };
    unsafe { close(fd) };
    if ptr == MAP_FAILED {
        write_all(STDERR, b"mmap failed\n");
        return 1;
    }
    let bytes = unsafe { slice::from_raw_parts(ptr as *const u8, len) };

    // "<path>: <len> bytes\n"
    let plen = strlen(path);
    write_all(STDOUT, unsafe { slice::from_raw_parts(path as *const u8, plen) });
    write_all(STDOUT, b": ");
    let mut nbuf = [0u8; 20];
    write_all(STDOUT, fmt_usize(len, &mut nbuf));
    write_all(STDOUT, b" bytes\n");

    // hex preview, first <= 64 bytes, 16 per row
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let preview = if len < 64 { len } else { 64 };
    let mut out = [0u8; 3 * 64 + 8];
    let mut w = 0;
    for i in 0..preview {
        if i % 16 == 0 && i != 0 {
            out[w] = b'\n';
            w += 1;
        }
        let b = bytes[i];
        out[w] = HEX[(b >> 4) as usize];
        w += 1;
        out[w] = HEX[(b & 0xf) as usize];
        w += 1;
        out[w] = b' ';
        w += 1;
    }
    out[w] = b'\n';
    w += 1;
    write_all(STDOUT, &out[..w]);

    unsafe { munmap(ptr, len) };
    0
}
