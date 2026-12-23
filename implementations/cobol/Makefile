COBC = cobc

.PHONY: all test

all: build/worker
build/worker: tuple-data.cpy tuple-copy.cpy
build/worker build/tests: counted-reduce.cpy
build/worker build/tests build/read-meter: counted.cpy counted-data.cpy
build/worker build/replay build/recording-tests: build/%: %.cob recordings-data.cpy recordings.cpy deflate-data.cpy deflate.cpy aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $< -lz

build/%: %.cob aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $<

test: build/read-meter build/replay build/recording-tests build/tests build/example build/worker
	./build/read-meter
	./build/replay
	./build/recording-tests
	./build/tests
	./build/example
	sh tuple-check.sh
	printf '%s\n' '{"seed":0,"budget":1,"program":{"kind":"weighted","p":5e-324}}' | ./build/worker | grep -q '"was_forced":false,"constraints":{"p":5e-324}'
	printf '%s\n' '{"seed":3,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}]}}' | ./build/worker | grep -Fq '"draws":[[false,[true,false,true]]]'
	printf '%s\n' '{"seed":3,"budget":1,"program":{"parts":[{"kind":"boolean"},{"kind":"integer","lo":0,"hi":32768}],"kind":"tuple"}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"integer","lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"affine","scale":2,"offset":1,"lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"counted","lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
