# Start here — the first hour with Seed

**Who this is for.** Someone who can write a loop in some language and wants to
write a real Seed program today, and someone teaching a first course who needs
to know which walls a beginner will hit and in what order.

**What this is not.** This is a tutorial, not the norm; see
[LANGUAGE.md](LANGUAGE.md) for the reference and [DEVELOPMENT.md](DEVELOPMENT.md)
for the gates that establish the implemented subset. The absences from the
core are summarized in [LANGUAGE.md §12](LANGUAGE.md#12-not-in-the-core).

Every Seed program below was compiled and run with the compiler in this tree on
Linux x86-64; output blocks and refusal messages are from the compiler.
The install commands are the ones `make install-check` runs into a temporary
prefix. If one of these snippets behaves differently on your machine, that is a
documentation defect, not your mistake.

---

## 1. Install, then run one program

You need a C compiler, bash 5+, awk, jq and coreutils. No Python, no network.

```sh
cc -std=c11 -O2 -o /tmp/seed0 bootstrap/*.c    # the stage-0 interpreter
make install PREFIX=/tmp/seed-prefix    # builds seedc, then installs it
export PATH=/tmp/seed-prefix/bin:$PATH
seed --version                                 # seed 0.1.7-alpha
```

`tools/seed/seed_install.sd` puts the compiler at `PREFIX/lib/seed/seedc` and a
`seed` wrapper at `PREFIX/bin/seed`. The bootstrap chain is `cc -> seed0 -> S1`:
the C stage-0 interpreter (`bootstrap/`, also `make -C bootstrap seed0`) builds
the compiler, and the compiler is written in Seed
([`compiler/seedc.sd`](../compiler/seedc.sd)).

```sd
// hello.sd
fn main() {
  print("hello world");
}
```

```sh
seed hello.sd && ./hello
```

```text
hello world
```

That is the whole setup. `seed hello.sd` writes `./hello`; `seed FILE.sd -o OUT`
chooses the name. To see whether a program is *accepted* without producing a
binary, run the checker alone — the `seed` wrapper does not take the flag, so
call the compiler directly:

```sh
/tmp/seed-prefix/lib/seed/seedc --check hello.sd   # semantic check, no emission
```

The checker runs before every emission, so a rejected program never becomes a
binary. That is not a convenience — it is the reason the refusals in §8 are
compile-time messages instead of run-time surprises.

---

## 2. The six shapes you will actually write

A program is a sequence of declarations. There are no classes, no imports of a
standard library you have to configure, and no `public` by default.

```sd
const LIMIT = 4;                 // compile-time constant, top level

struct Point { x: int; }         // fields need ';'

fn greet(name: string, times: int) -> string {
  return "hello, " + name + " x" + str(times);
}

fn main() {
  print(greet("seed", 3));       // print adds a newline
  let total = 0;                 // type inferred
  let n: int = 0;                // or annotated
  for i in 0..LIMIT {            // half-open: 0,1,2,3
    total = total + i;
  }
  print(total);
}
```

```text
hello, seed x3
6
```

Three notes a beginner needs and the grammar does not say loudly enough:

- `const` is **top level only**. Inside a function body the parser reports a
  positional error that does not name the cause — `seedc: line 2: expected ';'` —
  so this note exists because the message does not yet.
- `for i in a..b` does not include `b`.
- The semicolon between statements is optional, but a `struct` **field**
  separator is not — write `struct Point { x: int; }`.

The concept budget is deliberately small, and it is a measured table rather than
a feeling: **23 keywords, 12 type names, 27 safe builtins and 7 unsafe ones in
use today** ([`spec/budget.json`](../spec/budget.json), section 10 of
[LANGUAGE.md](LANGUAGE.md), and `make budget` prints both columns). The
number is a contract, and raising a limit requires a named consumer and a
measurement.

---

## 3. One memory rule, and why you can ignore it at first

> **Values copy. Resources move. `ref` borrows. The scope destroys.**

You do not need to internalize that sentence to write the programs in this page.
You need it the first time you assign something and wonder whether the original
changed. It does:

```sd
fn main() {
  let a = buffer(4);
  let b = a;          // a copy, not an alias
  b[0] = 65;
  print(a[0]);        // 0
  print(b[0]);        // 65
}
```

```text
0
65
```

There is no `free`, no GC and no lifetime to annotate: the block ends, the
memory is gone. A file or any struct holding one is a *resource* — it moves
rather than copies, because two owners would close the same descriptor twice.

For the ownership details and the reason `ref` exists, see
[LANGUAGE.md §8](LANGUAGE.md#8-memory-semantics-in-one-page).

---

## 4. Text: `len` counts bytes, `for` gives you runes

This is the second place beginners stop, and the compiler will not stop them,
because both answers are correct — they are just answers to different questions.

```sd
fn main() {
  let texto = "ação";
  let n = 0;
  for r in texto {                 // r is a rune: one iteration per character
    if r == 'a' || r == 'ã' || r == 'õ' {
      n = n + 1;
    }
  }
  print(n);
  print(len(texto));               // bytes, and O(1)
}
```

```text
2
6
```

`ação` is four characters and six bytes (`ç` and `ã` take two each). `len(s)` is
**bytes**. `for r in s` iterates **runes**. So a vowel count and a length can
disagree on the same string, and that is the point of beginner task 8:
[`examples/55_vowels.sd`](../examples/55_vowels.sd) is the reference program.

A `string` cannot be indexed at all — the refusal says so and points at the
alternatives:

```text
seedc: check: string has no byte indexing; iterate runes or slice
```

So read a byte with `byte_at(s, i)`, walk characters with `for r in s`, or take a
`slice`. Two strings compare with `==`, `<` and the rest in byte order (first
differing byte decides, a prefix is less — that is what `sortfield` sorts on).
To go from text to a number, `int(s)` accepts digits with an optional leading
`-` and nothing else — no spaces, no `+`, and `int("")` is a defined error rather
than 0. For anything with whitespace or a fallback, use `text_to_int` in section 7.

---

## 5. Collections: which one, and when

There are four, and the choice is decided by one question: **do you know the
size at compile time?**

### A fixed array holds integer types, and only those

```sd
fn main() {
  let a: [4]int = [5, 4, 9, 8];
  let total = 0;
  for i in 0..len(a) {
    total = total + a[i];
  }
  print(total);
  print(total / len(a));
}
```

```text
26
6
```

The moment the element is not an integer, the checker names the alternative:

```sd
let s: [2]string = ["a", "b"];
```
```text
seedc: check: an array element must be an integer type, not 'string' in 'main'; use a List
```

```sd
struct P { x: int; }
let p = P { x: 1 };
let a: [1]P = [p];
```
```text
seedc: check: an array cannot hold struct 'P' elements; use a List in 'main'
```

That is beginner task 7, and `examples/54_average.sd` is the reference program
spelled with a fixed array.

### `List[T]` holds everything else

```sd
fn main() {
  let scores = List[int]();
  push(ref scores, 90);
  push(ref scores, 70);
  push(ref scores, 95);
  let total = 0;
  for s in scores {
    total = total + s;
  }
  print(len(scores));
  print(total / len(scores));
  print(get(ref scores, 1));
}
```

```text
3
85
70
```

`push`/`pop`/`get`/`set`/`len` take `ref` where they mutate or read in place,
because the container must not be copied to be touched. `let l2 = l` **copies
deeply** — `push` to `l2` leaves `l` alone.

A `List` of structs is where the next gap appears: `for` over it is refused,
because a struct element is more than one word.

```sd
for s in room {                 // room is a List[Student]
  total = total + s.score;
}
```
```text
seedc: check: for-in over a List of multi-word elements is not supported yet
```

Index it instead, and this works today:

```sd
struct Student {
  name: string;
  score: int;
}

fn main() {
  let room = List[Student]();
  push(ref room, Student { name: "ana", score: 9 });
  push(ref room, Student { name: "bo", score: 7 });
  print(get(ref room, 0).name);
  let total = 0;
  for i in 0..len(room) {
    let s = get(ref room, i);
    total = total + s.score;
  }
  print(total);
}
```

```text
ana
16
```

### `Map[string, int]` and `Buf`

```sd
fn main() {
  let counts = Map[string, int]();
  set(ref counts, "z", 1);
  set(ref counts, "a", 2);
  set(ref counts, "m", 3);
  for k in counts {
    print(k);
    print(get(ref counts, k));
  }
}
```

```text
z
1
a
2
m
3
```

Keys come out in **insertion order**, which is what makes `sortfield --count`
possible without a second data structure. `Buf` is the byte builder: `bytes`
values do not concatenate (`§8`), so you accumulate into a `Buf` and take
`bytes(b)` at the end.

`clone(x)` is the explicit deep copy for `List`, `bytes` and structs.

### Nested containers, `bytes` fields and module names

The three additions that unblock real data code are a list of lists, a map whose
values are lists, and a `bytes` field that owns its buffer:

```sd
import "lib/adoption_lib.sd" as adopt;   // target file wins over the portable one
import "lib/adoption_extra.sd";          // alias defaults to the file stem

struct Blob {
  data: bytes;
  n: int;
}

fn main() {
  let grid = List[List[int]]();
  let row = List[int]();
  push(ref row, 1);
  push(ref row, 2);
  push(ref grid, row);       // the row moves into the grid
  grid[0][1] = 9;            // direct write, bounds checked once
  let copy = grid[0];        // reading materializes a deep copy
  print(copy[1]);            // 9

  let by_name = Map[string,List[int]]();
  let nums = List[int]();
  push(ref nums, 7);
  push(ref nums, 8);
  set(ref by_name, "k", nums);
  let got = by_name["k"];    // fresh copy; mutating it does not change the map
  print(got[1]);             // 8

  let raw = bytes("seed");
  let blob = Blob { data: raw, n: 4 };
  print(str(blob.data));     // seed
  print(adopt.tag());        // 1 when a <target>.sd file exists
  print(adoption_extra.extra_one());
}
```

`push(ref grid, row)` transfers the row; using `row` afterwards is a compile
error. Reading `grid[i]` or `m[k]` copies, writing `grid[i][j] = x` is direct.
`import "a/b.sd"` looks for `a/b/<target>.sd` first (`linux`, `windows`,
`macos`, `bare`) and falls back to `a/b.sd`; `as` names the module and
`adopt.tag()` only reaches `pub` declarations. The full program is
[`examples/90_adoption.sd`](../examples/90_adoption.sd), executed by the corpus
on every target.

A row-building loop is the CSV shape. Moving the row into the outer list and
rebinding it is accepted; moving without rebinding is still an error:

```sd
let rows = List[List[string]]();
let row = List[string]();
while ... {
  push(ref row, cell);
  push(ref rows, row);       // the row moves into rows
  row = List[string]();      // fresh row for the next iteration
}
```

[`examples/91_csv.sd`](../examples/91_csv.sd) parses three CSV rows, reads
cells through the nested copy, builds a `Map[string,List[string]]`, and prints
`ana bo cy 5 15 true` with `mem_live` at the baseline.

JSON-shaped data uses the same two containers. A parser that fills a `ref`
container avoids returning a nested value (returns of `List[List[T]]` and
`Map[K,List[T]]` are still refused):

```sd
let matrix = List[List[int]]();
parse_matrix(ref matrix, "[[1,2],[3,4]]");   // fills rows, no return
let first = matrix[0];                       // deep copy of one row
print(first[1]);
```

[`examples/92_json.sd`](../examples/92_json.sd) parses a matrix and an object
of arrays, prints `2 2 3 10 2 2 2 3 5 true`, and keeps `mem_live` at the
baseline.

HTTP is exercised through a loopback adoption gate rather than the corpus: a
Seed server imports the HTTP library with an alias and builds its response body
from `List[List[int]]` plus `Map[string,List[int]]`.

```sh
make http-adoption      # 200, {"sum":13}
```

The server is [`tests/http_adoption/server.sd`](../tests/http_adoption/server.sd);
`tests/gates/seed_http_adoption.sd` on Linux, macOS and Windows
start it, send one request and check the status and body. It runs inside
`gates-broad` (Linux), `gates-broad-macos` and the Windows gates.

---

## 6. Files and errors: two paths, and the one that costs time

There are no exceptions in Seed. A failure is either **fatal** or a **value you
must handle**, and you choose which by which builtin you call.

### Fatal: the shortest path

```sd
fn main() {
  write_file("in.tmp", "one\ntwo\nthree\n");
  let text = read_file("in.tmp");
  let n = 0;
  for r in text {
    if r == '\n' {
      n = n + 1;
    }
  }
  print(n);
}
```

```text
3
```

`read_file`/`write_file`/`open` `die` on error. For a script where a missing
input means the program cannot continue, that is the right tool and the least
code.

### Recoverable: `Result`, `?` and `match`

`try_read_file` returns `Result[string, string]`. You have to look at it:

```sd
fn first_line(p: string) -> Result[string, string] {
  let text = try_read_file(p)?;        // ? propagates the Err arm
  let n = 0;
  for r in text {
    if r == '\n' {
      break;
    }
    n = n + 1;
  }
  return Result.Ok(text[0..n]);
}

fn main() {
  write_file("in.tmp", "one\ntwo\nthree\n");
  match first_line("in.tmp") {
    Result.Ok(s) => { print(s); }
    Result.Err(e) => { print(e); }
  }
  match first_line("/no/such/file") {
    Result.Ok(s) => { print(s); }
    Result.Err(e) => { print("read failed"); }
  }
}
```

```text
one
read failed
```

The two rules that take the longest to get comfortable with:

1. **You cannot drop a `Result`/`Option`.** Ignoring one is a compile error (§8).
2. **`?` composes only inside one enum instantiation.** `Result[string, string]`
   and `Result[int, string]` are different types, so a function that reads text
   and returns a count needs one `match` at the boundary, not two `?`.

The canonical end-to-end program — read a file, count lines, write the count
back, with both `?` and `match` — is
[`examples/53_count_lines.sd`](../examples/53_count_lines.sd), and it is gated.

`exit(code)` sets the process status; `die(msg)` is the fatal path with a
message. Neither promises cleanup, so close what matters before dying, or return
a `Result` and let the caller decide.

---

## 7. The libraries that already exist

Text and file work that would need builtins is instead in
[`seed-libs`](https://github.com/aerunti/seed-libs), one self-contained file
per package, every function prefixed:

| Package | What it gives you |
|---|---|
| `text` | `text_lines`, `text_split_once`, `text_split_all`, `text_join`, `text_trim`, `text_to_int` (`-> Option[int]`), `text_starts_with`, `text_ends_with`, `text_contains`, `text_find`, `text_cmp` |
| `cli` | declarative schema: `cli_app_new`, `cli_add_bool/text/int`, `cli_add_command`, `cli_parse` (pure, errors in `CliParsed.error`), `cli_help_text`/`cli_version_text`, `cli_completion_bash/zsh/fish` |
| `fs` | `fs_read_text`, `fs_try_read_text`, `fs_read_lines`, `fs_try_read_lines`, `fs_write_text`, `fs_append_text`, `fs_write_lines`, `fs_copy_text`, and `FsOut`, a `resource` whose drop closes the file |
| `scan` | `scan_count_lines`, `scan_column_sum` over a borrowed `bytes`, and `scan_column_sum_copying` as the copying twin to compare against |

Imports are textual and resolved **relative to the file that imports them**. A
single-file build (`seed file.sd`) can import a sibling checkout directly:

```sd
import "../seed-libs/text/src/text.sd";
```

A **project** build (`seed build`) keeps imports inside the project. Vendor the
package under `src/deps` and declare it in `seed.toml`:

```sh
mkdir -p src/deps
cp -R ../seed-libs/text src/deps/text
cp -R ../seed-libs/fs src/deps/fs
```

```toml
[dependencies]
text = "src/deps/text"
fs = "src/deps/fs"
```

```sd
import "deps/text/src/text.sd";
import "deps/fs/src/fs.sd";

fn main() {
  write_file("in.txt", "one\ntwo\nthree\n");
  match fs_try_read_lines("in.txt") {
    Result.Ok(lines) => {
      print(len(lines));
      print(text_join(lines, "|"));
      print(get(ref lines, 1));
    }
    Result.Err(e) => { print(e); }
  }
}
```

```text
3
one|two|three
two
```

## 8. When the compiler says no

Six of the refusals a beginner meets are these, and all six name the fix.
(Verbatim, from the compiler in this tree.)

| Message | What you wrote | What to write |
|---|---|---|
| `check: an enum value (Result/Option) cannot be discarded; bind it, match it or use '?'` | `try_read_file(p);` | `let t = try_read_file(p)?;` or a `match` |
| `check: 'Ok' is a variant, not a function: write 'Result.Ok(...)'` | `let r = Ok(1);` | `let r: Result[int, string] = Result.Ok(1);` |
| `check: bytes support only == and != in this subset; build the result with a Buf and append_bytes` | `let c = a + b;` with `bytes` | a `Buf`, `append_bytes(ref b, ...)`, then `bytes(b)` |
| `check: cannot return a 'ref' List out of 'pick'` | `fn pick(ref l: List[int]) -> List[int] { return l; }` | return a copy, or let the caller keep ownership |
| `check: str() of an f64 is not in the subset; use print` | `print(str(3.5));` | `print(3.5);` |
| `check: '?' in 'main' propagates Result[int,string] but the function returns the declared return type; use match to convert the payload` | `f()?;` inside `fn main()` with no return type | a `match`, or give the function a `Result` return type |

And the one that is *not* a refusal but will still bite: `len(s)` counts bytes
where you wanted characters (§4). The compiler is right; you asked a different
question.

When you hit something else, check [DEVELOPMENT.md](DEVELOPMENT.md) for the
available gates and compare the result with the normative
[language reference](LANGUAGE.md). The language reference is broader than the
currently verified compiler subset; report a mismatch with a reproducer.

---

## 9. Where to go next

1. **Work through the examples** -- `54_average.sd`, `55_vowels.sd` and
   `53_count_lines.sd` cover simple computation, text iteration and file I/O.
2. **Read [LANGUAGE.md](LANGUAGE.md)** -- the norm: syntax, types, the builtin
   table, the modules rules.
3. **Read [LANGUAGE.md section 8](LANGUAGE.md#8-memory-semantics-in-one-page)**
   when a copy, move or `ref` surprises you.
4. **Skim [examples/](../examples/)** -- 90 programs, 87 of them numbered, each
   with a golden output file next to it and the great majority in the
   `make test-native` positive list. `04_memory_scope` and `13_copy` for
   section 3, `29_utf8` for section 4, `08_arrays` and `30_containers` for
   section 5, `32_result_option` and `49_try_read_file` for section 6,
   `72_for_map` and `73_string_order` for the two container facts section 5
   states, `78_view` for the one borrowed-`bytes` slice that does not copy.
5. **Check [LANGUAGE.md section 12](LANGUAGE.md#12-not-in-the-core)** before
   assuming another language's features are available. The core intentionally
   omits generics, closures and async; raw pointers require `unsafe`.

To check the whole toolchain instead of trusting this page:

```sh
make gates-fast        # the corpus, the refusals, the mutation controls
make install-check     # the installed `seed` really compiles and runs a program
../seed-lang/.build/seedc run-tests.sd run-tests && ./run-tests
```
