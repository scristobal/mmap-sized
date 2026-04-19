================================================================================
  mmap from scratch: C, Rust, and hand-rolled aarch64 asm
  A 3x3 tour of binary size, what the runtime costs, and where bytes go.
================================================================================

Platform: aarch64 Linux (Asahi Fedora 43, 16 KB pages)
Scope:    a program that memory-maps a file and prints <path>, its length,
          and a hex dump of the first 64 bytes. All nine binaries produce
          byte-identical output.


--------------------------------------------------------------------------------
THE 3x3 MATRIX
--------------------------------------------------------------------------------

Three languages x three build tiers:

              straight               _min                     _tiny
              --------               ----                     -----
    C         idiomatic              same source +            minimal source,
              code, -O2              size flags               -nostdlib, inline
                                                              svc syscalls

    Rust      idiomatic              same source +            #![no_std] +
              code, -O               size flags               libc only,
                                                              size flags

    Asm       full error paths       same source +            happy-path only,
              (usage, fail msg)      strip section hdrs       strip section hdrs


--------------------------------------------------------------------------------
FINAL SIZES (all produce identical output)
--------------------------------------------------------------------------------

                    straight       _min          _tiny
    C             71,856 B       6,352 B         668 B
    Rust       4,047,960 B     333,072 B      68,232 B
    Asm            1,016 B         735 B         561 B

Sorted ascending:

       561 B   mmap_asm_tiny
       668 B   mmap_c_tiny
       735 B   mmap_asm_min
     1,016 B   mmap_asm
     6,352 B   mmap_c_min
    68,232 B   mmap_rs_tiny
    71,856 B   mmap_c
   333,072 B   mmap_rs_min
 4,047,960 B   mmap_rs


--------------------------------------------------------------------------------
1. WHY RUST NEEDS A DEPENDENCY FOR mmap
--------------------------------------------------------------------------------

Rust's `std` doesn't expose mmap. The usual reason given is portability:
`mmap(2)` on Unix and `CreateFileMapping`/`MapViewOfFile` on Windows have
meaningfully different semantics (anonymous mappings, COW, sync/async flush,
SIGBUS on truncation, etc.). A portable wrapper that captures both is
nontrivial; so the ecosystem has `memmap2`.

But you don't need a crate. rustc links libc by default, so you can declare
the libc symbols yourself via `extern "C"` and call them. That's what `mmap.rs`
does.


--------------------------------------------------------------------------------
2. THE STRAIGHT COLUMN: IDIOMATIC CODE, STANDARD BUILD
--------------------------------------------------------------------------------

mmap.c       (57 lines)  cc -O2 -Wall -Wextra
mmap.rs      (81 lines)  rustc -O
mmap.S       (~140 instr)  cc -nostdlib -static -Wl,--build-id=none -s

Sizes: 72 KB, 4.0 MB, 1.0 KB.

The 55x gap between C and Rust is almost entirely:
  1. DWARF debug info (rustc ships it by default, even in release).
  2. libstd: static-linked, includes core::fmt, std::io, std::fs::File,
     std::path, panic handling, and the allocator.

The asm version is already small because it has no runtime and no libc —
just 29 instructions driving five syscalls, plus error paths and strings.


--------------------------------------------------------------------------------
3. THE _min COLUMN: SAME SOURCE, SIZE FLAGS
--------------------------------------------------------------------------------

mmap_c_min (6.4 KB):
    -Os -s
    -fno-unwind-tables -fno-asynchronous-unwind-tables
    -ffunction-sections -fdata-sections -Wl,--gc-sections
    -Wl,--build-id=none -Wl,-z,norelro -fno-stack-protector
Kills .eh_frame (unwind tables), BuildID note, RELRO padding, stack canary
setup, unused sections. .text barely moves (2872 -> 2513 B); the rest is ELF
metadata reduction.

mmap_rs_min (333 KB):
    -C opt-level=z -C lto=fat -C codegen-units=1
    -C panic=abort -C strip=symbols
Strip removes DWARF (4.0 MB -> 398 KB, the biggest win). LTO + single CGU
then collapses dead generics. panic=abort kills unwinding landing pads.
Result: 333 KB.

mmap_asm_min (735 B):
    same build as mmap_asm, plus objcopy --strip-section-headers
Section header table (~280 B) is only read by debuggers and readelf, never
by execve(2). Safe to drop.

Multipliers from straight -> _min:
    C    11.3x   (ELF metadata)
    Rust 12.2x   (debug info, then flags)
    Asm   1.4x   (section headers)


--------------------------------------------------------------------------------
4. THE _tiny COLUMN: MINIMAL SOURCE + EVERY TRICK
--------------------------------------------------------------------------------

The _min column still includes the language runtime: libstd for Rust, libc
+ crt1 for C. The _tiny column removes it.

mmap_rs_tiny (68 KB) — `mmap_tiny.rs`:
    #![no_std] #![no_main]
    - extern "C" fn main(argc, argv) — libc's crt1.o calls us directly.
    - Hand-rolled strlen, integer-to-decimal, hex writer.
    - Direct write(2) via #[link(name = "c")] extern "C".
    - #[panic_handler] just calls abort.
    - No allocator, no OsString, no formatting trait tree.
    Same size flags as _min. Source is 2.5x mmap.rs (134 vs 81 lines) —
    the hand-rolled formatters that libstd gave us for free.

mmap_c_tiny (668 B) — `mmap_tiny.c`:
    cc -nostdlib -static -no-pie -ffreestanding ...
    - No libc, no crt1. Custom `_start` via top-level __asm__ block.
    - Inline svc #0 syscalls as `static inline` C functions.
    - Same hand-rolled strlen / utoa / hex formatter pattern.
    - objcopy --strip-section-headers after link.
    Result is dramatic: C is 107 B larger than hand-written asm.

mmap_asm_tiny (561 B) — `mmap_tiny.S`:
    Drop usage/fail error paths, drop their rodata strings, keep the same
    hex/decimal formatters (needed for matching output).
    objcopy --strip-section-headers.


--------------------------------------------------------------------------------
5. SIZE BREAKDOWN AT THE FLOOR
--------------------------------------------------------------------------------

mmap_asm_tiny (561 B):

     64 B  ELF header            (magic, class, entry point, program hdr offset)
     56 B  Program header        (one PT_LOAD telling execve where to map)
     25 B  .rodata               ("0123456789abcdef", ": ", " bytes\n")
    ~410 B .text                 (~103 aarch64 instructions)
      6 B  alignment padding
    -----
    561 B

execve(2) requires at minimum the ELF header + one program header = 120 B of
ELF structure. Below that you need Brian Raiter's trick (overlap PH fields
into unused ELF header slots, ~150 B on aarch64) — fragile curiosity.


--------------------------------------------------------------------------------
6. WHAT LIVES IN EACH _tiny PATH
--------------------------------------------------------------------------------

All three do the same thing:

    1. Read argv[1] from the stack.
    2. openat(AT_FDCWD, path, O_RDONLY) -> fd.
    3. lseek(fd, 0, SEEK_END) -> len.
    4. mmap(NULL, len, PROT_READ, MAP_PRIVATE, fd, 0) -> ptr.
    5. close(fd).
    6. Compute strlen(path).
    7. write path, ": ", decimal(len), " bytes\n".
    8. for i in 0..min(len, 64):
         if i != 0 && i % 16 == 0: write "\n".
         format bytes[i] as two lowercase hex chars + space.
         write those three bytes.
    9. write "\n".
   10. exit(0).

What differs is purely the scaffolding around those calls.


--------------------------------------------------------------------------------
7. SYSCALL REFERENCE (aarch64 Linux)
--------------------------------------------------------------------------------

ABI:  args in x0..x5, syscall number in x8, trap via svc #0, return in x0
      (negative = -errno).

    openat = 56   close  = 57   lseek  = 62
    write  = 64   exit   = 93   mmap   = 222

Note: aarch64 has no `open` syscall; only `openat`. Pass AT_FDCWD = -100 as
the dirfd argument.

All six "real" syscall sites in the code:

    openat -> open the path
    lseek  -> get file length (SEEK_END, offset 0)
    mmap   -> map the file PROT_READ / MAP_PRIVATE
    close  -> file descriptor no longer needed once mapped
    write  -> one call per output chunk (path, ": ", digits, etc.)
    exit   -> clean termination


--------------------------------------------------------------------------------
8. LESSONS
--------------------------------------------------------------------------------

* "Rust binaries are huge" is really "libstd + formatting is huge". Drop
  libstd (mmap_rs_tiny) and Rust is within 100x of C — and same order of
  magnitude as asm. Same code gen quality, same linker, same libc.

* "C binaries are tiny" is really "libc is dynamic and not counted". Make
  C drop libc too (mmap_c_tiny) and you get within 20% of hand-written asm.

* The biggest wins are structural, not flags. Flags (the _min column)
  shrink by 1-12x. Removing the runtime (_tiny) shrinks by another 5-10x.

* The 3x3 shape is consistent: each row halves or decades with each tier.
  Language overhead stacks on top of compiler overhead stacks on top of
  "this is what execve needs to load."

* Default straight-build binary, in each language, is mostly NOT your code.
  mmap_c has 2.9 KB of code inside 72 KB of ELF+metadata+unwind+etc. The
  default configuration is generous on everything you probably don't need.

* The _min column matters most for Rust (4.0 MB -> 333 KB, 12x) because
  rustc defaults are the most generous. C defaults are already close to
  minimal code; the _min savings are mostly metadata. Asm barely moves.


--------------------------------------------------------------------------------
FILES
--------------------------------------------------------------------------------

  mmap.c          C with libc (printf, open, fstat, mmap, munmap)
  mmap_tiny.c     C without libc (inline svc syscalls, own _start)

  mmap.rs         Rust with std (File, println!)
  mmap_tiny.rs    Rust #![no_std] linking libc directly

  mmap.S          aarch64 asm with error paths
  mmap_tiny.S     aarch64 asm, happy path only

  Makefile        Nine targets, `make sizes` and `make verify`
