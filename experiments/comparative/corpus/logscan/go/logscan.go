package main

import (
	"bytes"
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
	lines := int64(bytes.Count(data, []byte{'\n'}))
	if len(data) > 0 && data[len(data)-1] != '\n' {
		lines++
	}
	errors := int64(bytes.Count(data, []byte("ERROR")))
	warns := int64(bytes.Count(data, []byte("WARN")))
	fmt.Printf("%d %d %d\n", lines, errors, warns)
}
