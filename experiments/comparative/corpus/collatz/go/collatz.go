// collatz.go — longest total stopping time below n. n arrives on stdin.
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

func steps(value int64) int64 {
	var count int64
	for value > 1 {
		if value%2 == 0 {
			value /= 2
		} else {
			value = 3*value + 1
		}
		count++
	}
	return count
}

func main() {
	n := readNumber()
	var best int64
	for i := int64(1); i < n; i++ {
		if s := steps(i); s > best {
			best = s
		}
	}
	fmt.Println(best)
}
