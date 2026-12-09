// resscope.go — 4 KiB buffer and one open-write-close of /dev/null per round;
// the checksum is read back before the buffer dies. n arrives on stdin: rounds.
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
	rounds := readNumber()
	b := make([]byte, 4096)
	v := int64(1)
	var acc int64
	for i := int64(0); i < rounds; i++ {
		for j := 0; j < 16; j++ {
			v = (v*1103515245 + 12345) % 2147483647
			b[j] = byte(v % 251)
		}
		f, err := os.OpenFile("/dev/null", os.O_WRONLY, 0)
		if err != nil {
			fmt.Fprintln(os.Stderr, "open")
			os.Exit(1)
		}
		if _, err := f.Write(b); err != nil {
			fmt.Fprintln(os.Stderr, "write")
			os.Exit(1)
		}
		f.Close()
		acc += int64(b[0]) + int64(b[15])
	}
	fmt.Println(acc)
}
