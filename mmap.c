// Standalone mmap demo. Build: `cc -O2 mmap.c -o mmap_c`
// Run:   `./mmap_c <path>`   — prints length and first 64 bytes as hex.

#include <fcntl.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s <path>\n", argv[0]);
        return 2;
    }
    const char *path = argv[1];

    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        perror("open");
        return 1;
    }

    struct stat st;
    if (fstat(fd, &st) < 0) {
        perror("fstat");
        close(fd);
        return 1;
    }
    size_t len = (size_t)st.st_size;
    if (len == 0) {
        fprintf(stderr, "cannot mmap an empty file\n");
        close(fd);
        return 1;
    }

    const uint8_t *bytes = mmap(NULL, len, PROT_READ, MAP_PRIVATE, fd, 0);
    if (bytes == MAP_FAILED) {
        perror("mmap");
        close(fd);
        return 1;
    }
    close(fd); // mapping keeps the file alive; fd no longer needed

    printf("%s: %zu bytes\n", path, len);
    size_t preview = len < 64 ? len : 64;
    for (size_t i = 0; i < preview; i++) {
        if (i % 16 == 0 && i != 0) putchar('\n');
        printf("%02x ", bytes[i]);
    }
    putchar('\n');

    munmap((void *)bytes, len);
    return 0;
}
