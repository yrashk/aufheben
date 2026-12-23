FIAT ?= /tmp/fiatasm
.PHONY: test
build/worker: worker.c build/worker.o
	$(CC) -O2 -Wall -Wextra $^ -Wl,-z,noexecstack -lm -l:libjson-c.so.5 -o $@

build/%.o: %.fi hegel.fi integer.fi
	mkdir -p build
	ln -sfn "$(abspath $(FIAT))/lib" build/lib
	cp $^ build/
	$(FIAT)/build/fiat build/$*.fi $@

test: build/test.o worker.c
	$(CC) -O2 -DSELF_TEST worker.c build/test.o -Wl,-z,noexecstack -lm -o build/test
	build/test

.PHONY: test-products
test-products: build/worker
	sh products.sh
