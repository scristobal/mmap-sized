// Hand-rolled aarch64 Linux mmap demo, with error handling.
// Output exactly matches mmap.c / mmap.rs:
//   <path>: <len> bytes\n
//   xx xx xx ... xx  (16 per line, lowercase, space-separated, first <=64 bytes)
//   \n
//
// Build: cc -nostdlib -static -Wl,--build-id=none -s mmap.S -o mmap_asm
//
// ABI:  args x0..x5,  svc #0,  return in x0.
// Syscalls: openat=56 close=57 lseek=62 write=64 exit=93 mmap=222.

    .text
    .global _start
_start:
    ldr     x0, [sp]                  // argc
    cmp     x0, #2
    b.ne    Lusage
    ldr     x19, [sp, #16]            // argv[1] = path

    // fd = openat(AT_FDCWD, path, O_RDONLY)
    mov     x0, #-100
    mov     x1, x19
    mov     x2, #0
    mov     x8, #56
    svc     #0
    tbnz    x0, #63, Lfail
    mov     x20, x0                   // fd

    // len = lseek(fd, 0, SEEK_END)
    mov     x1, #0
    mov     x2, #2
    mov     x8, #62
    svc     #0
    cmp     x0, #0
    b.le    Lfail
    mov     x21, x0                   // len

    // ptr = mmap(0, len, PROT_READ, MAP_PRIVATE, fd, 0)
    mov     x0, #0
    mov     x1, x21
    mov     x2, #1
    mov     x3, #2
    mov     x4, x20
    mov     x5, #0
    mov     x8, #222
    svc     #0
    tbnz    x0, #63, Lfail
    mov     x22, x0                   // ptr

    // close(fd)
    mov     x0, x20
    mov     x8, #57
    svc     #0

    // preview = min(len, 64)
    mov     x23, #64
    cmp     x21, #64
    csel    x23, x21, x23, lt

    // stack: 24-byte decimal buf + 8 bytes scratch
    sub     sp, sp, #32

    // write(1, path, strlen(path))
    mov     x24, #0
Lstrlen:
    ldrb    w0, [x19, x24]
    cbz     w0, Lstrlen_done
    add     x24, x24, #1
    b       Lstrlen
Lstrlen_done:
    mov     x0, #1
    mov     x1, x19
    mov     x2, x24
    mov     x8, #64
    svc     #0

    // write(1, ": ", 2)
    mov     x0, #1
    adrp    x1, Lcolon
    add     x1, x1, :lo12:Lcolon
    mov     x2, #2
    mov     x8, #64
    svc     #0

    // Format len as decimal into [sp..sp+24), right-to-left.
    add     x24, sp, #24              // end pointer
    mov     x25, #10
    mov     x0, x21
    cbnz    x0, Ldec_loop
    mov     w1, #48                   // '0'
    sub     x24, x24, #1
    strb    w1, [x24]
    b       Ldec_write
Ldec_loop:
    udiv    x3, x0, x25
    msub    x4, x3, x25, x0           // x4 = x0 - x3*10 (digit)
    add     w4, w4, #48
    sub     x24, x24, #1
    strb    w4, [x24]
    mov     x0, x3
    cbnz    x0, Ldec_loop
Ldec_write:
    mov     x0, #1
    mov     x1, x24
    add     x2, sp, #24
    sub     x2, x2, x24
    mov     x8, #64
    svc     #0

    // write(1, " bytes\n", 7)
    mov     x0, #1
    adrp    x1, Lbytes
    add     x1, x1, :lo12:Lbytes
    mov     x2, #7
    mov     x8, #64
    svc     #0

    // Hex dump loop: for i in 0..preview
    adrp    x26, Lhex
    add     x26, x26, :lo12:Lhex
    mov     x25, #0                   // i
Lhex_loop:
    cmp     x25, x23
    b.ge    Lhex_done

    // if i != 0 && (i % 16 == 0) write "\n"
    cbz     x25, Lno_nl
    and     x0, x25, #15
    cbnz    x0, Lno_nl
    mov     w0, #10                   // '\n'
    strb    w0, [sp]
    mov     x0, #1
    mov     x1, sp
    mov     x2, #1
    mov     x8, #64
    svc     #0
Lno_nl:
    // emit "<hi><lo> "
    ldrb    w0, [x22, x25]
    lsr     w1, w0, #4
    and     w2, w0, #15
    ldrb    w1, [x26, x1]
    ldrb    w2, [x26, x2]
    mov     w3, #32                   // ' '
    strb    w1, [sp]
    strb    w2, [sp, #1]
    strb    w3, [sp, #2]
    mov     x0, #1
    mov     x1, sp
    mov     x2, #3
    mov     x8, #64
    svc     #0

    add     x25, x25, #1
    b       Lhex_loop
Lhex_done:
    // final "\n"
    mov     w0, #10
    strb    w0, [sp]
    mov     x0, #1
    mov     x1, sp
    mov     x2, #1
    mov     x8, #64
    svc     #0

    add     sp, sp, #32
    mov     x0, #0
    mov     x8, #93
    svc     #0

Lusage:
    mov     x0, #2
    adrp    x1, Lusage_msg
    add     x1, x1, :lo12:Lusage_msg
    mov     x2, #(Lusage_end - Lusage_msg)
    mov     x8, #64
    svc     #0
    mov     x0, #2
    mov     x8, #93
    svc     #0

Lfail:
    mov     x0, #2
    adrp    x1, Lfail_msg
    add     x1, x1, :lo12:Lfail_msg
    mov     x2, #(Lfail_end - Lfail_msg)
    mov     x8, #64
    svc     #0
    mov     x0, #1
    mov     x8, #93
    svc     #0

    .section .rodata
Lcolon:     .ascii ": "
Lbytes:     .ascii " bytes\n"
Lhex:       .ascii "0123456789abcdef"
Lusage_msg: .ascii "usage: mmap_asm <path>\n"
Lusage_end:
Lfail_msg:  .ascii "syscall failed\n"
Lfail_end:
