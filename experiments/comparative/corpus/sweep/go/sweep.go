// sweep.go — a fresh 8-element slice per round, scored, then left to the
// garbage collector. That is the direct Go spelling of the policy seed-core
// prices: build, pass by value, destroy at scope exit.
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

func score(v []int64) int64 {
	var acc int64
	for i, x := range v {
		acc += x * int64(i%8+1)
	}
	return acc
}

func main() {
	rounds := readNumber()
	v := int64(1)
	var total int64
	for i := int64(0); i < rounds; i++ {
		xs := make([]int64, 8)
		for k := 0; k < 8; k++ {
			v = (v*1103515245 + 12345) % 2147483647
			xs[k] = v % 1000
		}
		total += score(xs)
	}
	fmt.Println(total)
}
