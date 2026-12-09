// chunk.go — weighted checksum of an LCG payload in 64-byte windows. Go passes
// a sub-slice (a view), which is the natural form here; seed-core copies the
// slice by value, and that copy is what the chunk ratio prices.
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

func checksum(b []byte) int64 {
	var acc int64
	for i, c := range b {
		acc += int64(c) * int64(i%7+1)
	}
	return acc
}

func main() {
	n := int(readNumber())
	data := make([]byte, n)
	v := int64(1)
	for i := 0; i < n; i++ {
		v = (v*1103515245 + 12345) % 2147483647
		data[i] = byte(v % 256)
	}
	var total int64
	for off := 0; off < n; {
		hi := off + 64
		if hi > n {
			hi = n
		}
		total += checksum(data[off:hi])
		off = hi
	}
	fmt.Println(total)
}
