COBC = cobc

.PHONY: all test

all: build/worker

build/%: %.cob aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $<

test: build/tests build/example build/worker
	./build/tests
	./build/example
