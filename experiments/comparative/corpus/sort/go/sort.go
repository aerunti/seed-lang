// sort.go — deterministic LCG bytes in [0,250], in-place heapsort, then four
// observations of the sorted result. n arrives on stdin. Go passes a slice, so
// the sift-down is a function on the buffer, not a copy of it.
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

func siftDown(a []byte, root, end int64) {
	for root*2+1 < end {
		child := root*2 + 1
		if child+1 < end && a[child] < a[child+1] {
			child++
		}
		if a[root] >= a[child] {
			return
		}
		a[root], a[child] = a[child], a[root]
		root = child
	}
}

func main() {
	n := readNumber()
	a := make([]byte, n)
	v := int64(1)
	for i := int64(0); i < n; i++ {
		v = (v*1103515245 + 12345) % 2147483647
		a[i] = byte(v % 251)
	}
	for start := n/2 - 1; start >= 0; start-- {
		siftDown(a, start, n)
	}
	for end := n - 1; end > 0; end-- {
		a[0], a[end] = a[end], a[0]
		siftDown(a, 0, end)
	}
	var runs int64 = 1
	for i := int64(1); i < n; i++ {
		if a[i] != a[i-1] {
			runs++
		}
	}
	fmt.Printf("%d\n%d\n%d\n%d\n", a[0], a[n/2], a[n-1], runs)
}
