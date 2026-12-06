package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"sort"
	"strconv"
)

var levelNames = [4]string{"DEBUG", "INFO", "WARN", "ERROR"}

// stats holds everything computed from the input file.
type stats struct {
	total  int
	valid  int
	counts [4]int
	msgs   [4]map[string]int
}

func (s *stats) addMessage(level int, msg string) {
	s.counts[level]++
	if s.msgs[level] == nil {
		s.msgs[level] = make(map[string]int)
	}
	s.msgs[level][msg]++
}

// analyze splits data into LF-terminated lines (stripping one CR immediately
// before an LF) and aggregates every line.
func analyze(data []byte) stats {
	var s stats
	start := 0
	for i := 0; i < len(data); i++ {
		if data[i] != '\n' {
			continue
		}
		line := data[start:i]
		if len(line) > 0 && line[len(line)-1] == '\r' {
			line = line[:len(line)-1]
		}
		s.addLine(line)
		start = i + 1
	}
	if start < len(data) {
		// Final line without a trailing LF: a CR here is not part of CRLF.
		s.addLine(data[start:])
	}
	return s
}

func (s *stats) addLine(line []byte) {
	s.total++
	level, msg, ok := parseLine(line)
	if !ok {
		return
	}
	s.valid++
	s.addMessage(level, msg)
}

// parseLine accepts exactly "AAAA-MM-DD HH:MM:SS LEVEL[ message]".
// It returns the level index and the message (which may be empty).
func parseLine(line []byte) (int, string, bool) {
	if len(line) < 24 {
		return 0, "", false
	}
	for i := 0; i < 19; i++ {
		if !validTimestampByte(i, line[i]) {
			return 0, "", false
		}
	}
	if line[19] != ' ' {
		return 0, "", false
	}
	rest := line[20:]
	level, llen, ok := matchLevel(rest)
	if !ok {
		return 0, "", false
	}
	if len(rest) == llen {
		return level, "", true
	}
	if rest[llen] != ' ' {
		return 0, "", false
	}
	return level, string(rest[llen+1:]), true
}

func validTimestampByte(i int, b byte) bool {
	switch i {
	case 4, 7:
		return b == '-'
	case 10:
		return b == ' '
	case 13, 16:
		return b == ':'
	default:
		return b >= '0' && b <= '9'
	}
}

func matchLevel(rest []byte) (int, int, bool) {
	if len(rest) >= 5 {
		switch string(rest[:5]) {
		case "DEBUG":
			return 0, 5, true
		case "ERROR":
			return 3, 5, true
		}
	}
	if len(rest) >= 4 {
		switch string(rest[:4]) {
		case "INFO":
			return 1, 4, true
		case "WARN":
			return 2, 4, true
		}
	}
	return 0, 0, false
}

type entry struct {
	msg   string
	count int
}

// topEntries returns the at most n most frequent messages: count descending,
// ties broken by message bytes ascending. Go string comparison is bytewise.
func topEntries(m map[string]int, n int) []entry {
	es := make([]entry, 0, len(m))
	for msg, count := range m {
		es = append(es, entry{msg: msg, count: count})
	}
	sort.Slice(es, func(i, j int) bool {
		if es[i].count != es[j].count {
			return es[i].count > es[j].count
		}
		return es[i].msg < es[j].msg
	})
	if len(es) > n {
		es = es[:n]
	}
	return es
}

func writeReport(w io.Writer, s *stats, levelFilter int, top int) error {
	bw := bufio.NewWriter(w)
	write := func(format string, args ...any) {
		fmt.Fprintf(bw, format, args...)
	}
	write("total=%d\n", s.total)
	write("valid=%d\n", s.valid)
	write("malformed=%d\n", s.total-s.valid)

	printBlock := func(level int) {
		write("level=%s count=%d\n", levelNames[level], s.counts[level])
		for _, e := range topEntries(s.msgs[level], top) {
			bw.WriteString(strconv.Itoa(e.count))
			bw.WriteByte('\t')
			bw.WriteString(e.msg)
			bw.WriteByte('\n')
		}
	}

	if levelFilter >= 0 {
		printBlock(levelFilter)
	} else {
		for level := 0; level < 4; level++ {
			if s.counts[level] > 0 {
				printBlock(level)
			}
		}
	}
	return bw.Flush()
}

func usageText() string {
	return "usage: logstats --file <path> [--level <LEVEL>] [--top N]\n" +
		"  --file <path>   input log file (required, once)\n" +
		"  --level <LEVEL> DEBUG, INFO, WARN or ERROR (optional, once)\n" +
		"  --top N         print at most N messages per level (1..1000000, default 3)\n" +
		"  -h, --help      show this help\n"
}

type options struct {
	file     string
	hasFile  bool
	level    int // -1 means no filter
	hasLevel bool
	top      int
	hasTop   bool
}

func parseTop(s string) (int, bool) {
	if s == "" {
		return 0, false
	}
	n := 0
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c < '0' || c > '9' {
			return 0, false
		}
		n = n*10 + int(c-'0')
		if n > 1000000 {
			return 0, false
		}
	}
	if n < 1 {
		return 0, false
	}
	return n, true
}

func parseLevel(s string) (int, bool) {
	for i, name := range levelNames {
		if s == name {
			return i, true
		}
	}
	return 0, false
}

// parseArgs implements the frozen CLI contract. It returns ok=false and an
// error message for any usage error.
func parseArgs(args []string) (options, string, bool) {
	opt := options{level: -1, top: 3}
	for i := 0; i < len(args); {
		arg := args[i]
		switch arg {
		case "--file":
			if opt.hasFile {
				return opt, "--file given twice", false
			}
			if i+1 >= len(args) {
				return opt, "--file requires a value", false
			}
			opt.file = args[i+1]
			opt.hasFile = true
			i += 2
		case "--level":
			if opt.hasLevel {
				return opt, "--level given twice", false
			}
			if i+1 >= len(args) {
				return opt, "--level requires a value", false
			}
			lvl, ok := parseLevel(args[i+1])
			if !ok {
				return opt, "invalid --level value", false
			}
			opt.level = lvl
			opt.hasLevel = true
			i += 2
		case "--top":
			if opt.hasTop {
				return opt, "--top given twice", false
			}
			if i+1 >= len(args) {
				return opt, "--top requires a value", false
			}
			n, ok := parseTop(args[i+1])
			if !ok {
				return opt, "invalid --top value", false
			}
			opt.top = n
			opt.hasTop = true
			i += 2
		default:
			return opt, "unknown argument: " + arg, false
		}
	}
	if !opt.hasFile {
		return opt, "--file is required", false
	}
	if opt.file == "" {
		return opt, "--file path must not be empty", false
	}
	return opt, "", true
}

// run executes the command and returns its process exit code.
func run(args []string, stdout, stderr io.Writer) int {
	if len(args) == 1 && (args[0] == "-h" || args[0] == "--help") {
		io.WriteString(stdout, usageText())
		return 0
	}

	opt, msg, ok := parseArgs(args)
	if !ok {
		fmt.Fprintf(stderr, "error: %s\n", msg)
		return 2
	}

	data, err := os.ReadFile(opt.file)
	if err != nil {
		fmt.Fprintf(stderr, "error: cannot read %s\n", opt.file)
		return 1
	}

	s := analyze(data)
	if err := writeReport(stdout, &s, opt.level, opt.top); err != nil {
		fmt.Fprintf(stderr, "error: cannot write output\n")
		return 1
	}
	return 0
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}
