FC = gfortran
FFLAGS = -O2
flags = $(FFLAGS) -std=f2018 -fwrapv -ffp-contract=off -Jbuild

.PHONY: all test
all: build/worker

build/aufheben.o: aufheben.f90
	mkdir -p build
	$(FC) $(flags) -c $< -o $@

build/products.o: products.f90 build/aufheben.o
	$(FC) $(flags) -c $< -o $@

build/%: %.f90 build/products.o build/aufheben.o
	$(FC) $(flags) $^ -o $@

test: build/tests build/example build/dependent build/worker
	./build/tests
	./build/example
	./build/dependent
