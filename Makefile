PREFIX ?= /usr/local

build:
	swift build -c release

install: build
	install -d $(PREFIX)/bin
	install .build/release/macclean $(PREFIX)/bin/macclean

uninstall:
	rm -f $(PREFIX)/bin/macclean

clean:
	swift package clean

.PHONY: build install uninstall clean
