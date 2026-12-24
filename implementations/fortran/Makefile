vpath %.f90 examples
FC = gfortran
FFLAGS = -O2
flags = $(FFLAGS) -Werror=trampolines -std=f2018 -fwrapv -ffp-contract=off -Jbuild

.PHONY: all test
all: build/worker

build/aufheben.o: aufheben.f90 build/recordings.o
	mkdir -p build
	$(FC) $(flags) -c $< -o $@

build/products.o: products.f90 build/aufheben.o
	$(FC) $(flags) -c $< -o $@

build/short_deflate.o: short_deflate.f90
	mkdir -p build
	$(FC) $(flags) -c $< -o $@

build/recordings.o: recordings.f90 build/short_deflate.o
	mkdir -p build
	$(FC) $(flags) -c $< -o $@

build/scalar.o: scalar.f90 build/aufheben.o
	$(FC) $(flags) -c $< -o $@

build/worker: worker.f90 build/scalar.o build/products.o build/aufheben.o build/recordings.o build/short_deflate.o
	$(FC) $(flags) $^ -lz -o $@

build/replay build/recording_tests: build/%: %.f90 build/recordings.o build/short_deflate.o
	$(FC) $(flags) $^ -lz -o $@

build/%: %.f90 build/products.o build/aufheben.o build/recordings.o build/short_deflate.o
	$(FC) $(flags) $^ -lz -o $@

build/scalar_tests: build/scalar.o

test: build/scalar_tests build/batch build/duration build/postage build/replay build/recording_tests build/tests build/example build/dependent build/samples build/worker
	./build/scalar_tests
	./build/batch
	./build/duration
	./build/postage
	./build/recording_tests
	./build/replay
	./build/tests
	./build/example
	./build/dependent
	./build/samples
