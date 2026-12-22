package main

import (
	"bufio"
	"fmt"
	"hegel.dev/go/hegel"
	"os"
)

func main() {
	in := bufio.NewScanner(os.Stdin)
	in.Buffer(nil, 16<<20)
	for in.Scan() {
		fmt.Println(string(hegel.ExecuteProgram(in.Bytes())))
	}
	if err := in.Err(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
