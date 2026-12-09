// prime.go — count primes below n by 6k±1 trial division. n arrives on stdin.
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

func isPrime(value int64) bool {
	if value <= 1 {
		return false
	}
	if value <= 3 {
		return true
	}
	if value%2 == 0 || value%3 == 0 {
		return false
	}
	for d := int64(5); d*d <= value; d += 6 {
		if value%d == 0 || value%(d+2) == 0 {
			return false
		}
	}
	return true
}

func main() {
	n := readNumber()
	var count int64
	for i := int64(2); i < n; i++ {
		if isPrime(i) {
			count++
		}
	}
	fmt.Println(count)
}
