RUSTC  ?= rustc
CC     ?= gcc

# ---- straight: idiomatic code, standard build ----
RUSTFLAGS ?= -O
CFLAGS    ?= -O2 -Wall -Wextra
ASMFLAGS  ?= -nostdlib -static -Wl,--build-id=none -s

# ---- _min: same source, size-optimizing flags ----
MIN_RUSTFLAGS ?= -C opt-level=z -C lto=fat -C codegen-units=1 \
                 -C panic=abort -C strip=symbols

MIN_CFLAGS ?= -Os -s \
              -fno-unwind-tables -fno-asynchronous-unwind-tables \
              -ffunction-sections -fdata-sections -Wl,--gc-sections \
              -Wl,--build-id=none -Wl,-z,norelro \
              -fno-stack-protector

# ---- _tiny: minimal source, every byte counted ----
TINY_RUSTFLAGS ?= $(MIN_RUSTFLAGS)

TINY_CFLAGS ?= -nostdlib -static -no-pie -ffreestanding -s \
               -Os -fno-unwind-tables -fno-asynchronous-unwind-tables \
               -ffunction-sections -fdata-sections -Wl,--gc-sections \
               -Wl,--build-id=none -fno-stack-protector

STRIP_HDRS ?= objcopy --strip-section-headers

BINS := mmap_c  mmap_c_min  mmap_c_tiny  \
        mmap_rs mmap_rs_min mmap_rs_tiny \
        mmap_asm mmap_asm_min mmap_asm_tiny

.PHONY: all clean run sizes verify
all: $(BINS)

# --- C ---
mmap_c: mmap.c
	$(CC) $(CFLAGS) $< -o $@

mmap_c_min: mmap.c
	$(CC) $(MIN_CFLAGS) $< -o $@

mmap_c_tiny: mmap_tiny.c
	$(CC) $(TINY_CFLAGS) $< -o $@
	$(STRIP_HDRS) $@

# --- Rust ---
mmap_rs: mmap.rs
	$(RUSTC) $(RUSTFLAGS) $< -o $@

mmap_rs_min: mmap.rs
	$(RUSTC) $(MIN_RUSTFLAGS) $< -o $@

mmap_rs_tiny: mmap_tiny.rs
	$(RUSTC) $(TINY_RUSTFLAGS) $< -o $@

# --- Asm ---
mmap_asm: mmap.S
	$(CC) $(ASMFLAGS) $< -o $@

mmap_asm_min: mmap.S
	$(CC) $(ASMFLAGS) $< -o $@
	$(STRIP_HDRS) $@

mmap_asm_tiny: mmap_tiny.S
	$(CC) $(ASMFLAGS) $< -o $@
	$(STRIP_HDRS) $@

run: all
	@for b in $(BINS); do echo "== $$b =="; ./$$b mmap.c; done

sizes: all
	@/usr/bin/ls -la $(BINS) | awk '{printf "%-18s %s\n", $$NF, $$5}' | sort -k2 -n

verify: all
	@ref=$$(./mmap_c mmap.c); \
	for b in $(BINS); do \
	  out=$$(./$$b mmap.c); \
	  if [ "$$out" = "$$ref" ]; then echo "OK  $$b"; \
	  else echo "FAIL $$b"; fi; \
	done

clean:
	rm -f $(BINS)
