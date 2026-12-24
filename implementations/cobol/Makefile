vpath %.cob examples
COBC = cobc

.PHONY: all test

all: build/worker
build/example build/change build/property-tests build/worker: inputs-data.cpy scalar-data.cpy scalar.cpy save-inputs.cpy
build/worker: tuple-data.cpy tuple-copy.cpy tuple-replay.cpy projection.cpy
build/worker build/tests: counted-reduce.cpy
build/worker build/tests build/read-meter: counted.cpy counted-data.cpy
build/example build/change build/property-tests: property-data.cpy property.cpy
build/example build/change build/property-tests build/worker build/replay build/recording-tests: build/%: %.cob recordings-data.cpy recordings.cpy deflate-data.cpy deflate.cpy aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $< -lz

build/%: %.cob aufheben.cpy aufheben-data.cpy
	mkdir -p build
	$(COBC) -free -x -o $@ $<

test: build/property-tests build/change build/read-meter build/replay build/recording-tests build/tests build/example build/worker
	./build/read-meter
	./build/replay
	./build/recording-tests
	./build/tests
	./build/example
	./build/change
	./build/property-tests
	COBC="$(COBC)" sh property-check.sh
	sh tuple-check.sh
	printf '%s\n' '{"seed":0,"budget":1,"program":{"kind":"weighted","p":5e-324}}' | ./build/worker | grep -q '"was_forced":false,"constraints":{"p":5e-324}'
	printf '%s\n' '{"seed":3,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}]}}' | ./build/worker | grep -Fq '"draws":[[false,[true,false,true]]]'
	printf '%s\n' '{"seed":3,"budget":1,"program":{"parts":[{"kind":"boolean"},{"kind":"integer","lo":0,"hi":65536}],"kind":"tuple"}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"seed":3,"budget":1,"program":{"parts":[{"kind":"boolean"},{"kind":"integer","lo":0,"hi":32768}],"kind":"tuple"}}' | ./build/worker | grep -Fq '"status":"pass"'
	printf '%s\n' '{"seed":4,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"integer","lo":65000,"hi":65535},{"kind":"integer","lo":0,"hi":123}]}}' | ./build/worker | grep -Fq '"draws":[[65535,71]]'
	printf '%s\n' '{"seed":0,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"integer","lo":32768,"hi":32768}]}}' | ./build/worker | grep -Fq '"draws":[[32768]]'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"integer","lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"affine","scale":2,"offset":1,"lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
	printf '%s\n' '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"counted","lo":0,"hi":0}}' | ./build/worker | grep -Fq '"error"'
build/example build/change build/property-tests build/worker: scalar-data.cpy scalar.cpy inputs-data.cpy save-inputs.cpy
