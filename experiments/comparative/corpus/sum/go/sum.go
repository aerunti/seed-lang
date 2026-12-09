// sum.go — Σ i for i in [0,n). n arrives on stdin so no compiler can close the
// form: every target does the same per-iteration work.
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
	var total int64
	for i := int64(0); i < n; i++ {
		total += i
	}
	fmt.Println(total)
}
