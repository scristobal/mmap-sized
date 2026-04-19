// Ultra-minimal aarch64 mmap. No error handling. Output matches mmap.c/rs.
    .text
    .global _start
_start:
    ldr     x19, [sp, #16]            // argv[1] = path

    // openat(AT_FDCWD, path, O_RDONLY)
    mov     x0, #-100
    mov     x1, x19
    mov     x2, #0
    mov     x8, #56
    svc     #0
    mov     x20, x0                   // fd

    // lseek(fd, 0, SEEK_END)
    mov     x1, #0
    mov     x2, #2
    mov     x8, #62
    svc     #0
    mov     x21, x0                   // len

    // mmap(0, len, PROT_READ, MAP_PRIVATE, fd, 0)
    mov     x0, #0
    mov     x1, x21
    mov     x2, #1
    mov     x3, #2
    mov     x4, x20
    mov     x5, #0
    mov     x8, #222
    svc     #0
    mov     x22, x0                   // ptr

    // preview = min(len, 64)
    mov     x23, #64
    cmp     x21, #64
    csel    x23, x21, x23, lt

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

    // decimal(len) -> [sp..sp+24)
    add     x24, sp, #24
    mov     x25, #10
    mov     x0, x21
Ldec_loop:
    udiv    x3, x0, x25
    msub    x4, x3, x25, x0
    add     w4, w4, #48
    sub     x24, x24, #1
    strb    w4, [x24]
    mov     x0, x3
    cbnz    x0, Ldec_loop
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

    // hex loop
    adrp    x26, Lhex
    add     x26, x26, :lo12:Lhex
    mov     x25, #0
Lhex_loop:
    cmp     x25, x23
    b.ge    Lhex_done
    cbz     x25, Lno_nl
    and     x0, x25, #15
    cbnz    x0, Lno_nl
    mov     w0, #10
    strb    w0, [sp]
    mov     x0, #1
    mov     x1, sp
    mov     x2, #1
    mov     x8, #64
    svc     #0
Lno_nl:
    ldrb    w0, [x22, x25]
    lsr     w1, w0, #4
    and     w2, w0, #15
    ldrb    w1, [x26, x1]
    ldrb    w2, [x26, x2]
    mov     w3, #32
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
    mov     w0, #10
    strb    w0, [sp]
    mov     x0, #1
    mov     x1, sp
    mov     x2, #1
    mov     x8, #64
    svc     #0

    mov     x0, #0
    mov     x8, #93
    svc     #0

    .section .rodata
Lcolon: .ascii ": "
Lbytes: .ascii " bytes\n"
Lhex:   .ascii "0123456789abcdef"
