COBC = cobc

.PHONY: all test

all: build/worker

build/%: %.cob aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $<

test: build/tests build/example build/worker
	./build/tests
	./build/example
	printf '%s\n' '{"seed":0,"budget":1,"program":{"kind":"weighted","p":5e-324}}' | ./build/worker | grep -q '"was_forced":false,"constraints":{"p":5e-324}'
