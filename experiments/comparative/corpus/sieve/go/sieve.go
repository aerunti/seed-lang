// sieve.go — Eratosthenes over one byte per candidate, the same three passes
// as every other target: zeroed allocation, fill ones, mark, count.
package main

import (
	"fmt"
	"io"
	"os"
)

func readNumber() int64 {
	b, _ := io.ReadAll(os.Stdin)
	var v int64
	for _, c := range b {
		if c >= '0' && c <= '9' {
			v = v*10 + int64(c-'0')
		}
	}
	return v
}

func main() {
	n := readNumber()
	flags := make([]byte, n)
	for i := int64(2); i < n; i++ {
		flags[i] = 1
	}
	for p := int64(2); p*p < n; p++ {
		if flags[p] == 1 {
			for m := p * p; m < n; m += p {
				flags[m] = 0
			}
		}
	}
	var count int64
	for i := int64(2); i < n; i++ {
		if flags[i] == 1 {
			count++
		}
	}
	fmt.Println(count)
}
