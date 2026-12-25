vpath %.c examples
CFLAGS ?= -O2 -std=c11 -Wall -Wextra -Werror -ffp-contract=off
JSON_LIB ?= -ljson-c

.PHONY: all test
all: build/worker
build/worker build/giant_tests: CPPFLAGS += -DAH_EXTENDED
build/worker: tuple.inc float.inc projection.inc dependent.inc
build/worker build/verify: LDLIBS += $(JSON_LIB)
build/%: %.c hegel.c hegel.h internal.h float_sample.inc float_shrink.inc big.inc scalar.inc pair.inc list.inc product.inc short_deflate.inc
	mkdir -p build
	$(CC) -I. $(CPPFLAGS) $(CFLAGS) $< hegel.c $(LDLIBS) -lm -lz -o $@
test: build/giant_tests build/tests build/mirror build/pages build/index
	./build/giant_tests
	./build/tests
	./build/mirror
	./build/pages
	./build/index
