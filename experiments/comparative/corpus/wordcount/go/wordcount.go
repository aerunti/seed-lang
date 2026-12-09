package main

import (
	"fmt"
	"io"
	"os"
)

func main() {
	data, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	var lines, words int64
	inWord := false
	for _, c := range data {
		if c == '\n' {
			lines++
		}
		space := c == ' ' || c == '\t' || c == '\n' || c == '\r'
		if space {
			inWord = false
		} else if !inWord {
			words++
			inWord = true
		}
	}
	if len(data) > 0 && data[len(data)-1] != '\n' {
		lines++
	}
	fmt.Printf("%d %d %d\n", lines, words, len(data))
}
