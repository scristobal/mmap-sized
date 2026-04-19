// No-libc, no-crt C. Inline aarch64 Linux syscalls via svc #0.
// Build: cc -nostdlib -static -no-pie -ffreestanding -Os ... mmap_tiny.c
// Output matches mmap.c / mmap.rs.

typedef unsigned long size_t;
typedef long          ssize_t;

#define SYS_openat  56
#define SYS_close   57
#define SYS_lseek   62
#define SYS_write   64
#define SYS_exit    93
#define SYS_mmap    222

#define AT_FDCWD    (-100L)
#define O_RDONLY    0
#define SEEK_END    2
#define PROT_READ   1
#define MAP_PRIVATE 2

static inline long sc1(long n, long a) {
    register long x8 __asm__("x8") = n;
    register long x0 __asm__("x0") = a;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x8) : "memory");
    return x0;
}
static inline long sc3(long n, long a, long b, long c) {
    register long x8 __asm__("x8") = n;
    register long x0 __asm__("x0") = a;
    register long x1 __asm__("x1") = b;
    register long x2 __asm__("x2") = c;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2) : "memory");
    return x0;
}
static inline long sc6(long n, long a, long b, long c, long d, long e, long f) {
    register long x8 __asm__("x8") = n;
    register long x0 __asm__("x0") = a;
    register long x1 __asm__("x1") = b;
    register long x2 __asm__("x2") = c;
    register long x3 __asm__("x3") = d;
    register long x4 __asm__("x4") = e;
    register long x5 __asm__("x5") = f;
    __asm__ volatile("svc #0"
        : "+r"(x0)
        : "r"(x8), "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5)
        : "memory");
    return x0;
}

static size_t slen(const char *s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}

static void w(const void *p, size_t n) {
    sc3(SYS_write, 1, (long)p, (long)n);
}

static size_t utoa(unsigned long n, char *buf) {
    if (n == 0) { buf[0] = '0'; return 1; }
    char tmp[24];
    size_t i = 0;
    while (n) { tmp[i++] = '0' + (n % 10); n /= 10; }
    for (size_t j = 0; j < i; j++) buf[j] = tmp[i - 1 - j];
    return i;
}

static const char hex[] = "0123456789abcdef";

__attribute__((noreturn, used))
void body(const char *path) {
    long fd  = sc3(SYS_openat, AT_FDCWD, (long)path, O_RDONLY);
    long len = sc3(SYS_lseek, fd, 0, SEEK_END);
    unsigned char *p =
        (unsigned char *)sc6(SYS_mmap, 0, len, PROT_READ, MAP_PRIVATE, fd, 0);
    sc1(SYS_close, fd);

    w(path, slen(path));
    w(": ", 2);
    char nbuf[24];
    w(nbuf, utoa((unsigned long)len, nbuf));
    w(" bytes\n", 7);

    size_t preview = (size_t)len < 64 ? (size_t)len : 64;
    char out[3];
    out[2] = ' ';
    for (size_t i = 0; i < preview; i++) {
        if (i % 16 == 0 && i != 0) w("\n", 1);
        unsigned char b = p[i];
        out[0] = hex[b >> 4];
        out[1] = hex[b & 0xf];
        w(out, 3);
    }
    w("\n", 1);

    sc1(SYS_exit, 0);
    __builtin_unreachable();
}

// Entry point: read argv[1] from the stack, tail-call body(argv[1]).
// Top-level asm — no C prologue.
__asm__(
    ".global _start\n"
    "_start:\n"
    "    ldr x0, [sp, #16]\n"
    "    b   body\n"
);
