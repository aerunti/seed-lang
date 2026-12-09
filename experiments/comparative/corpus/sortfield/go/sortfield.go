package main

import (
	"fmt"
	"io"
	"os"
	"sort"
)

func main() {
	data, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	keys := make([]int64, 0, 1024)
	pos := 0
	for pos < len(data) {
		var key int64
		for pos < len(data) && data[pos] != '\t' {
			c := data[pos]
			if c >= '0' && c <= '9' {
				key = key*10 + int64(c-'0')
			}
			pos++
		}
		keys = append(keys, key)
		for pos < len(data) && data[pos] != '\n' {
			pos++
		}
		pos++
	}
	if len(keys) == 0 {
		fmt.Println("0 0 0 0 0")
		return
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i] < keys[j] })
	var sum int64
	for i := 0; i < len(keys); i += 100 {
		sum += keys[i]
	}
	fmt.Printf("%d %d %d %d %d\n", len(keys), keys[0], keys[len(keys)-1],
		keys[len(keys)/2], sum)
}
