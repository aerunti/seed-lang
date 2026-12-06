package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// runCLI invokes run with in-memory streams.
func runCLI(t *testing.T, args ...string) (code int, stdout, stderr string) {
	t.Helper()
	var out, errb strings.Builder
	code = run(args, &out, &errb)
	return code, out.String(), errb.String()
}

// writeFile creates name in a fresh temp dir and returns its absolute path.
func writeFile(t *testing.T, name string, content []byte) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), name)
	if err := os.WriteFile(path, content, 0o644); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
	return path
}

const aggLog = `2026-01-01 10:00:00 INFO starting service
2026-01-01 10:00:01 DEBUG cache warm
2026-01-01 10:00:02 INFO request received
2026-01-01 10:00:03 WARN slow response
2026-01-01 10:00:04 ERROR connection refused
2026-01-01 10:00:05 INFO request received
2026-01-01 10:00:06 DEBUG cache warm
2026-01-01 10:00:07 INFO request received
2026-01-01 10:00:08 ERROR connection refused
2026-01-01 10:00:09 INFO shutting down
`

func TestAggregationAndBlocks(t *testing.T) {
	path := writeFile(t, "app.log", []byte(aggLog))
	code, out, errb := runCLI(t, "--file", path)
	if code != 0 || errb != "" {
		t.Fatalf("code=%d stderr=%q", code, errb)
	}
	want := `total=10
valid=10
malformed=0
level=DEBUG count=2
2	cache warm
level=INFO count=5
3	request received
1	shutting down
1	starting service
level=WARN count=1
1	slow response
level=ERROR count=2
2	connection refused
`
	if out != want {
		t.Fatalf("stdout mismatch\n--- got ---\n%s--- want ---\n%s", out, want)
	}
}

func TestTieOrderingIsBytewiseAscending(t *testing.T) {
	log := `2026-01-01 00:00:00 INFO beta
2026-01-01 00:00:01 INFO beta
2026-01-01 00:00:02 INFO alpha
2026-01-01 00:00:03 INFO alpha
2026-01-01 00:00:04 INFO gamma
2026-01-01 00:00:05 INFO gamma
2026-01-01 00:00:06 INFO A
2026-01-01 00:00:07 INFO Z
2026-01-01 00:00:08 INFO a
2026-01-01 00:00:09 INFO z
2026-01-01 00:00:10 INFO é
2026-01-01 00:00:11 INFO 
`
	path := writeFile(t, "ties.log", []byte(log))
	code, out, _ := runCLI(t, "--file", path, "--top", "100")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := "total=12\nvalid=12\nmalformed=0\nlevel=INFO count=12\n" +
		"2\talpha\n2\tbeta\n2\tgamma\n" +
		"1\t\n1\tA\n1\tZ\n1\ta\n1\tz\n1\té\n"
	if out != want {
		t.Fatalf("stdout mismatch\n--- got ---\n%q\n--- want ---\n%q", out, want)
	}
}

func TestTopLimits(t *testing.T) {
	path := writeFile(t, "app.log", []byte(aggLog))

	code, out, _ := runCLI(t, "--file", path, "--top", "1")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	if !strings.Contains(out, "level=INFO count=5\n3\trequest received\n") ||
		strings.Contains(out, "shutting down") {
		t.Fatalf("unexpected --top 1 output:\n%s", out)
	}

	code, out, _ = runCLI(t, "--file", path, "--top", "100")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	// 5 INFO messages is fewer than 100: all appear.
	if !strings.Contains(out, "3\trequest received\n1\tshutting down\n1\tstarting service\n") {
		t.Fatalf("unexpected --top 100 output:\n%s", out)
	}
}

func TestMalformedLines(t *testing.T) {
	log := `
not a log line
2019-13-99 99:99:99 INFO shape only
2026-01-01 10:00:00 info lowercase
2026-01-01 10:00:00 TRACE bad level
2026-01-01 10:00:00  INFO double space
2026-01-01 10:00:00 INFO valid one
 2026-01-01 10:00:00 INFO leading space
2026-01-01 10:00:00 INFO	tab is not separator
2026-01-01 10:00:00 INFO 
`
	path := writeFile(t, "bad.log", []byte(log))
	code, out, _ := runCLI(t, "--file", path)
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := `total=10
valid=3
malformed=7
level=INFO count=3
1	
1	shape only
1	valid one
`
	if out != want {
		t.Fatalf("stdout mismatch\n--- got ---\n%s--- want ---\n%s", out, want)
	}
}

func TestEmptyFile(t *testing.T) {
	path := writeFile(t, "empty.log", nil)
	code, out, errb := runCLI(t, "--file", path)
	if code != 0 || errb != "" {
		t.Fatalf("code=%d stderr=%q", code, errb)
	}
	if out != "total=0\nvalid=0\nmalformed=0\n" {
		t.Fatalf("unexpected output %q", out)
	}
}

func TestLevelFilter(t *testing.T) {
	path := writeFile(t, "app.log", []byte(aggLog))

	code, out, _ := runCLI(t, "--file", path, "--level", "WARN")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := "total=10\nvalid=10\nmalformed=0\nlevel=WARN count=1\n1\tslow response\n"
	if out != want {
		t.Fatalf("filter WARN: got %q want %q", out, want)
	}

	// A filtered level still prints its block.
	code, out, _ = runCLI(t, "--file", path, "--level", "ERROR", "--top", "1")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want = "total=10\nvalid=10\nmalformed=0\nlevel=ERROR count=2\n2\tconnection refused\n"
	if out != want {
		t.Fatalf("filter ERROR: got %q want %q", out, want)
	}
}

func TestFilterAbsentLevel(t *testing.T) {
	path := writeFile(t, "info.log", []byte("2026-01-01 00:00:00 INFO hi\n"))
	code, out, _ := runCLI(t, "--file", path, "--level", "ERROR")
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := "total=1\nvalid=1\nmalformed=0\nlevel=ERROR count=0\n"
	if out != want {
		t.Fatalf("got %q want %q", out, want)
	}
}

func TestEmptyMessagesMerge(t *testing.T) {
	log := "2026-01-01 00:00:00 INFO\n" +
		"2026-01-01 00:00:01 INFO \n" +
		"2026-01-01 00:00:02 INFO  leading space\n"
	path := writeFile(t, "empty-msg.log", []byte(log))
	code, out, _ := runCLI(t, "--file", path)
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := "total=3\nvalid=3\nmalformed=0\nlevel=INFO count=3\n2\t\n1\t leading space\n"
	if out != want {
		t.Fatalf("got %q want %q", out, want)
	}
}

func TestCRLFAndNoFinalNewline(t *testing.T) {
	crlf := "2026-05-01 01:02:03 INFO first\r\n" +
		"2026-05-01 01:02:04 ERROR second\r\n" +
		"2026-05-01 01:02:05 TRACE malformed\r\n"
	path := writeFile(t, "crlf.log", []byte(crlf))
	code, out, _ := runCLI(t, "--file", path)
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want := "total=3\nvalid=2\nmalformed=1\nlevel=INFO count=1\n1\tfirst\nlevel=ERROR count=1\n1\tsecond\n"
	if out != want {
		t.Fatalf("CRLF: got %q want %q", out, want)
	}

	nonl := "2026-06-01 00:00:00 INFO one\n2026-06-01 00:00:01 WARN two"
	path = writeFile(t, "nonl.log", []byte(nonl))
	code, out, _ = runCLI(t, "--file", path)
	if code != 0 {
		t.Fatalf("code=%d", code)
	}
	want = "total=2\nvalid=2\nmalformed=0\nlevel=INFO count=1\n1\tone\nlevel=WARN count=1\n1\ttwo\n"
	if out != want {
		t.Fatalf("no-final-newline: got %q want %q", out, want)
	}
}

func TestMissingFile(t *testing.T) {
	missing := filepath.Join(t.TempDir(), "nope.log")
	code, out, errb := runCLI(t, "--file", missing)
	if code != 1 {
		t.Fatalf("code=%d want 1", code)
	}
	if out != "" {
		t.Fatalf("stdout must be empty, got %q", out)
	}
	if !strings.HasPrefix(errb, "error:") {
		t.Fatalf("stderr must start with error:, got %q", errb)
	}
}

func TestUsageErrors(t *testing.T) {
	path := writeFile(t, "app.log", []byte(aggLog))
	cases := []struct {
		name string
		args []string
	}{
		{"no args", nil},
		{"file missing value", []string{"--file"}},
		{"top missing value", []string{"--file", path, "--top"}},
		{"level missing value", []string{"--file", path, "--level"}},
		{"top zero", []string{"--file", path, "--top", "0"}},
		{"top negative", []string{"--file", path, "--top", "-1"}},
		{"top too large", []string{"--file", path, "--top", "1000001"}},
		{"top text", []string{"--file", path, "--top", "x"}},
		{"top plus sign", []string{"--file", path, "--top", "+1"}},
		{"unknown flag", []string{"--file", path, "--verbose"}},
		{"extra positional", []string{"--file", path, "extra"}},
		{"bad level", []string{"--file", path, "--level", "info"}},
		{"empty level", []string{"--file", path, "--level", ""}},
		{"repeated file", []string{"--file", path, "--file", path}},
		{"repeated top", []string{"--file", path, "--top", "1", "--top", "2"}},
		{"repeated level", []string{"--file", path, "--level", "INFO", "--level", "WARN"}},
		{"help plus arg", []string{"--help", "--file", path}},
		{"file equals form", []string{"--file=" + path}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			code, out, errb := runCLI(t, tc.args...)
			if code != 2 {
				t.Fatalf("code=%d want 2", code)
			}
			if out != "" {
				t.Fatalf("stdout must be empty, got %q", out)
			}
			if !strings.HasPrefix(errb, "error:") {
				t.Fatalf("stderr must start with error:, got %q", errb)
			}
		})
	}
}

func TestHelp(t *testing.T) {
	for _, flag := range []string{"-h", "--help"} {
		code, out, errb := runCLI(t, flag)
		if code != 0 {
			t.Fatalf("%s: code=%d want 0", flag, code)
		}
		if errb != "" {
			t.Fatalf("%s: stderr must be empty, got %q", flag, errb)
		}
		first, _, _ := strings.Cut(out, "\n")
		if !strings.HasPrefix(first, "usage:") {
			t.Fatalf("%s: first line %q does not start with usage:", flag, first)
		}
	}
}

func TestDirectoryIsReadError(t *testing.T) {
	dir := t.TempDir()
	code, out, errb := runCLI(t, "--file", dir)
	if code != 1 || out != "" || !strings.HasPrefix(errb, "error:") {
		t.Fatalf("code=%d out=%q err=%q", code, out, errb)
	}
}

func TestLargeFile(t *testing.T) {
	var b strings.Builder
	levels := []string{"INFO", "WARN", "DEBUG", "ERROR"}
	for i := 0; i < 100000; i++ {
		b.WriteString("2026-01-01 00:00:00 ")
		b.WriteString(levels[i%4])
		b.WriteString(" message ")
		b.WriteString(strconv.Itoa(i % 500))
		b.WriteByte('\n')
	}
	path := writeFile(t, "big.log", []byte(b.String()))
	code, out, errb := runCLI(t, "--file", path, "--top", "3")
	if code != 0 || errb != "" {
		t.Fatalf("code=%d stderr=%q", code, errb)
	}
	if !strings.HasPrefix(out, "total=100000\nvalid=100000\nmalformed=0\n") {
		t.Fatalf("unexpected large output prefix: %q", out[:min(80, len(out))])
	}
	if got := strings.Count(out, "level="); got != 4 {
		t.Fatalf("got %d level blocks, want 4", got)
	}
}
