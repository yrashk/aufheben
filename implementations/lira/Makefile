vpath %.fi examples
FIAT ?= /tmp/fiatasm
.PHONY: test
build/worker: worker.c replay.h build/worker.o build/replay.o build/pack.o
	$(CC) -O2 -Wall -Wextra $(filter-out %.h,$^) -Wl,-z,noexecstack -lm -l:libjson-c.so.5 -lgmp -lz -lcrypto -o $@

build/%.o: %.fi hegel.fi integer.fi counted.fi reduce.fi single.fi groups.fi
	mkdir -p build
	ln -sfn "$(abspath $(FIAT))/lib" build/lib
	cp $^ build/
	$(FIAT)/build/fiat build/$*.fi $@

test: build/test.o worker.c test-replay
	$(CC) -O2 -DSELF_TEST worker.c build/test.o -Wl,-z,noexecstack -lm -o build/test
	build/test

.PHONY: test-products
test-products: build/worker
	sh products.sh

.PHONY: test-replay
test-replay: build/replay.o replay_test.c replay.h
	$(CC) -O2 -Wall -Wextra replay_test.c build/replay.o -Wl,-z,noexecstack -o build/replay_test
	build/replay_test

.PHONY: test-pack
test-pack: build/pack.o pack_test.c
	$(CC) -O2 -Wall -Wextra pack_test.c build/pack.o -Wl,-z,noexecstack -lz -o build/pack_test
	build/pack_test

.PHONY: lamp
lamp: build/lamp.o worker.c
	$(CC) -O2 -DLAMP_TEST worker.c build/lamp.o -Wl,-z,noexecstack -lm -o build/lamp
	build/lamp
