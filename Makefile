CC         ?= cc
ARCH_FLAGS ?= -march=native
CFLAGS     ?= -O3 $(ARCH_FLAGS) -flto -Wall -Wextra -Werror
PREFIX     ?= $(HOME)/.local
BINDIR     := $(PREFIX)/bin

.PHONY: all install clean

all: build/qs-fast-ipc build/qs-net-watch

build:
	mkdir -p build

build/qs-fast-ipc: native/qs-fast-ipc.c | build
	$(CC) $(CFLAGS) -o $@ $<

build/qs-net-watch: native/qs-net-watch.c | build
	$(CC) $(CFLAGS) -o $@ $<

install: all
	install -d "$(BINDIR)"
	install -m 0755 build/qs-fast-ipc "$(BINDIR)/qs-fast-ipc"
	install -m 0755 build/qs-net-watch "$(BINDIR)/qs-net-watch"

clean:
	rm -rf build
