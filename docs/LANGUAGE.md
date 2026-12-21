# Seed language reference (0.1 alpha)

This is the language contract for the current core. The native compiler is
[`../compiler/seedc.sd`](../compiler/seedc.sd); tests establish
which parts of the contract are currently implemented. Use
[DEVELOPMENT.md](DEVELOPMENT.md) for verification commands and
[ROADMAP.md](../ROADMAP.md) for known areas of incomplete support.

The formal grammar is in [`../spec/grammar.ebnf`](../spec/grammar.ebnf).

## 1. Overview

A program is a sequence of declarations:

```sd
// hello.sd
fn main() {
  print("hello, world");
}
```

There are no classes, traits, exceptions, GC nor manual `free` in the
core. Generics are monomorphized (§4.1.1–§4.1.4) and local closures capture
by value without escaping (§4.1.6), both in the implemented subset.
There are functions, structs, arrays, strings, buffers, files, `ref` for
borrowing during a call and `unsafe` for raw memory.

## 2. Lexical

- Identifiers: `[A-Za-z_][A-Za-z0-9_]*`; any length, including 1.
- Comments: `//` to the end of the line.
- Integer literals: decimal (`42`), hexadecimal (`0x2A`), binary (`0b1010`),
  with optional `_` (`1_000`).
- Float literals: `1.5`, `1e9`, `1.5e-3`.
- String literals: `"texto"` with escapes `\n \t \r \0 \\ \"`.
- Boolean literals: `true`, `false`.
- Semicolon is **optional** between statements; the parser uses the grammar,
  not the newline, to delimit.
- Braces `{ }` delimit blocks and **create scopes**.

Reserved keywords (23):

```text
fn let const if else while for in return break continue
struct enum match import pub unsafe ref true false spawn parallel resource
```

## 3. Types

### 3.1 Data types

| Type | Semantics | Copy? |
|---|---|---|
| `int` | signed 64-bit integer; overflow wraps | yes |
| `i32` | signed 32-bit integer; wrap | yes |
| `u32` | unsigned 32-bit integer; wrap | yes |
| `u64` | unsigned 64-bit integer; wrap | yes |
| `u8` | unsigned 8-bit integer; wrap | yes |
| `f32` | IEEE-754 binary32 | yes |
| `f64` | IEEE-754 binary64 | yes |
| `bool` | `true`/`false` | yes |
| `rune` | a Unicode scalar (0..0x10FFFF, without surrogates) | yes |
| `string` | immutable UTF-8 text, valid by construction | yes (value semantics) |
| `bytes` | mutable byte sequence | yes (value semantics) |
| `[N]T` | fixed array of `N` elements | yes, if `T` is copyable |
| `struct` | nominal record | yes, if all fields are copyable |
| `file` | file handle | **no** (resource) |
| `void` | absence of a return value | — |

`ref T` is not a value type: it is the form of a borrowed parameter (§5.3).

### 3.2 Copy and resource rule

A type is **copyable** if all of its components are copyable. A type is
a **resource** if it contains a resource (for example `file`). The rule is
recursive:

- `int`, `bool`, `f64`, `string`, `bytes`, `[N]int`, `Point { x: int }` are
  copyable;
- `file`, `[4]file` and a declared `resource` (§3.6) are resources; a plain
  `struct` cannot carry a `file` field.

Assigning, passing or returning a copyable value **copies**. Assigning, passing or
returning a resource **moves**: the source becomes invalid and using it is a compilation
error (or an error defined at runtime, when static analysis does not reach).

Builtins are the explicit exception: they receive resources by **borrow**
during the call, not by move. `write(f, ...)`,
`close(f)` and `is_open(f)` do not invalidate `f`; `try_close(f)` consumes the
handle; `join(t)` consumes the task handle. The ownership table is in §7.1.1.

### 3.3 Strings, bytes and `rune`

```sd
let s = "coração";
print(len(s));        // 9 — bytes, not characters
for r in s {          // iterates runes
  print(r);           // c o r a ç ã o
}
print(s[3..9]);       // "ação" — byte slice, at a rune boundary
print('ç');           // rune literal
print(u32('ç'));      // 231
let b = bytes(s);     // mutable copy
b[0] = 67;
print(str(b));        // "Coração"
```

- `string` is **valid UTF-8 by construction**, immutable. `len(s)` counts
  **bytes** (O(1) in the backend; the prototype re-encodes); the rune count is
  O(n) and is done by iterating.
- `string` **has no byte indexing** (`s[i]` is a compilation error). The
  programmer chooses: iterate runes (`for r in s`) or slice with
  `s[a..b]`. This eliminates the classic bug of `s[i]` returning half a character.
- `s[a..b]` slices by **byte** offset, half-open, and requires that `a`
  and `b` be at a rune boundary; otherwise it is an error defined at runtime. Since
  `string` is immutable, the backend can do the slice in O(1) sharing the
  buffer; the prototype copies.
- `byte_at(s, i)` reads a byte (O(1), checked). It is the explicit door for
  binary protocols and for the UTF-8 implementation in the library.
- `bytes` is mutable, indexable by `u8`, with `len`, `+` (concatenation) and
  `b[a..b]` (copy).
- `bytes(s)` copies the string; `str(b)` validates UTF-8 and fails with `die` if the
  sequence is invalid. `str(rune)` encodes the character.
- `rune` is its own type, not a `u32`: it has the literal `'x'`, prints the
  character, compares with `==` and does not take part in arithmetic. Convert with
  `u32(r)` and `rune(n)` (or `rune("x")`).
- Normalization, case folding, graphemes and display width are library,
  not core.

### 3.4 Arrays

```sd
let a: [3]int = [1, 2, 3];
a[0] = 10;
print(a[1]);
```

- The size is part of the type and must be an **integer literal** ≥ 0 in v0.1.
  Using `const`/a constant expression as size is an R1.0 decision; the current
  grammar only accepts the literal. Meanwhile, kernel examples use literals.
- An index outside `[0, N)` is an error defined at runtime (`index out of bounds`).
- `len(a)` returns `N`.
- An array literal must have exactly `N` elements.
- Arrays of resources are resources; when leaving the scope, each element is destroyed.

### 3.5 Structs

```sd
struct Point {
  x: int;
  y: int;
}

let p = Point { x: 1, y: 2 };
print(p.x);
p.y = 3;
```

- Structs are nominal; there is no inheritance, methods or traits. Generic
  structs are in §4.1.2.
- Fields are accessed by `.`; the order and the layout are deterministic.
- A plain struct cannot carry a `file` field; declare a `resource` (§3.6)
  instead.
- Structs are not comparable with `==` in v0.1; compare fields.

### 3.6 User resources

A `resource` declares a linear value that owns the resources in its fields and
is destroyed automatically. A plain `struct` cannot carry a `file` field.

```sd
resource File {
  f: file;
}

fn put(ref x: File, s: string) -> int {
  return write(x.f, s);
}

fn main() {
  let out = File { f: open("out.txt", "w") };  // constructed in place
  put(ref out, "hello");                        // borrowed through ref
}                                               // generated drop closes f
```

- The generated drop releases the `file` fields in declaration order at scope
  end, `return` and `break`; the wrapper holds each handle exactly once.
- The value is linear: it **moves** (`let b = a`), passes by value (the callee
  owns the copy) and returns (the caller becomes the owner). Assignment,
  `List`/array storage, `print`, discard and moving out of a `ref` are
  refused.
- A constructor returns a literal: `fn make() -> File { return File { f:
  open(...) }; }`.
- A `file` field may be initialized by a `Result[file, E]` expression followed
  by `?`. The success handle moves into the resource. On error, fields already
  initialized in that literal are released before the function returns.
- A resource literal may be passed directly to a by-value resource parameter.
  The temporary owns its fields until the call transfers them to the callee.
- A struct containing a resource is also moved when bound, returned or passed
  by value. Its nested resources follow the same ownership and cleanup rules.
- v0 limits: only `file` fields, no nested resources, no explicit `close`, and
  a user resource cannot be an enum payload yet.

### 3.7 `void`

`fn main()` and functions without `->` return `void`. `return;` is permitted. Using the
result of a `void` function in an expression is an error.

## 4. Declarations

### 4.1 Functions

```sd
fn add(a: int, b: int) -> int {
  return a + b;
}

fn main() {
  print(add(2, 3));
}
```

- Parameters have a mandatory type.
- The return type is optional; if absent, it is `void`. Functions that return
  a value must declare `-> T` (the prototype infers, but the recommended form is
  explicit).
- `main` is mandatory, unique, and without parameters. It may return `void`
  or `int`; an `int` return value is passed to the process as its exit status.
  The `Result` exit forms are not implemented in this slice and are refused by
  the checker instead of being used as a raw status.
- Calls are direct by name. A named function can also be used as a value of
  type `fn(T,...) -> R` in the E4.1 subset (§4.1.5); calls through a value are
  still resolved at compile time.
- Recursion is permitted; exhausting the stack is a defined fatal error.
- `unsafe fn` declares a function that exposes a raw operation; the body is an
  unsafe boundary and the call site requires an `unsafe` block (§5.5).
- The function body is a scope; parameters and locals are destroyed on return,
  except the returned value, which is copied/moved to the caller.

#### 4.1.1 Generic functions (E3.1)

```sd
fn identity[T](x: T) -> T {
  return x;
}

print(identity[int](7));
```

- Type parameters are declared after the function name and must be given
  explicitly at the call site; inference is not implemented yet.
- The compiler specializes one concrete function per ordered tuple of type
  arguments. The generic template is checked and emitted through its
  specializations, not directly.
- Type parameters substitute into parameter types, the return type, and `let`
  annotations in the body. A type parameter used to construct a container such
  as `List[T]()` is not in the current slice.
- Generic `struct`/`enum` declarations, recursive generic functions and
  generic functions with no type arguments are outside this slice and are
  diagnosed.
- A generic function is visible by name after its declaration; explicit type
  arguments are required even when they could be inferred. A call site must
  appear after the template declaration in this slice.

#### 4.1.2 Generic structs and enums (E3.2)

```sd
struct Pair[T] { first: T; second: T; }
enum Maybe[T] { Some(T); None; }

let p = Pair[int] { first: 1, second: 2 };
let m = Maybe[int].Some(5);
```

- Type parameters are declared after the type name and must be given explicitly
  at every use; inference is not implemented yet.
- Each concrete tuple instantiates one concrete struct/enum with substituted
  field or payload types. Layout, copy/move and drop follow the concrete types.
- Generic struct literals, annotations, parameters, returns, enum constructors
  and match patterns accept the `Type[args]` form.
- A generic struct may contain `List[T]` and direct type-parameter fields.
  Generic resources, recursive generic types and type parameters nested inside
  another generic type in a template remain outside this slice.
- A call site or type use must appear after the template declaration.

#### 4.1.3 Generic inference and recursion (E3.3)

```sd
fn identity[T](x: T) -> T { return x; }
print(identity(7));            // infers int

fn countdown[T](x: T, n: int) -> T {
  if n <= 0 { return x; }
  return countdown(x, n - 1);  // recursive specialization
}
```

- A generic function call may omit the type arguments when every type
  parameter is inferable from a direct argument (scalar literal, struct/enum
  literal, `List[T]()` literal) or from a `List[T]` parameter.
- A variable argument does not expose its type to the inference pass; write
  `identity[int](x)` explicitly in that case.
- Recursive generic functions specialize to the same concrete tuple and reuse
  that instance; a changing tuple is bounded by the compiler's instantiation
  limit and diagnosed when exceeded.
- Inference for generic `struct`/`enum` construction is not in this slice.

#### 4.1.4 Generic resources and construction inference (E3.4)

```sd
resource Box[T] { value: T; }
struct Pair[T] { first: T; second: T; }
enum Maybe[T] { Some(T); None; }

let b = Box { value: 9 };          // infers Box[int]
let p = Pair { first: 1, second: 2 };
let m = Maybe.Some(5);             // infers Maybe[int]
```

- `resource` declarations may be generic; each concrete tuple gets its own
  layout and drop behavior.
- Generic `struct` and resource literals infer type arguments from their field
  values; generic enum constructors infer from their payloads.
- A variant with no payload (for example `Maybe.None`) and a variable argument
  do not provide enough information; write `Maybe[int].None` or the explicit
  type arguments.
- Generic resources follow the same ownership rules as non-generic resources.

#### 4.1.5 Named function values (E4.1)

```sd
fn inc(x: int) -> int { return x + 1; }

fn apply(x: int, f: fn(int) -> int) -> int {
  return f(x);
}

print(apply(4, inc));            // 5

let g: fn(int) -> int = inc;
print(g(4));                     // 5
g = dec;
print(g(4));                     // 4
```

- `fn(T,...) -> R` names a function value; parameters and returns support the
  scalar subset `int`, `bool` and `string` (plus `void` return) in this slice.
- A named function used as a value becomes an `N_FNVAL`: the parser only does
  this when the name is not a local, parameter or match binding.
- A call through a function value dispatches by comparing the stored function
  id against the same-signature named functions; no indirect ABI is needed.
- A `let` binding of a function value requires an explicit `fn(...)` annotation.
  Passing a function directly to a `fn(...)` parameter or to a same-signature
  function variable is checked.
- Implemented for Linux/Windows/macOS x86-64. `macos-arm64` rejects function
  values with a diagnostic (fail-closed) until its backend grows the dispatch.
- Not in this slice: closures (E5), function values with `ref` parameters,
  multi-word return types, anonymous function literals, and storing function
  values in containers or structs.

#### 4.1.6 Local closures with capture (E5.1)

```sd
fn main() {
  let base = 10;
  let f = fn(x: int) -> int { return x + base; };
  print(f(1));                 // 11
  base = 100;
  print(f(1));                 // still 11: capture by value
}
```

- A closure literal is `fn(params) -> R { body }` in expression position. It is
  only accepted as the initializer of `let f = ...`; an annotation is not used.
- Parameters and the return type are `int` in this slice, and every captured
  local must be `int`. Captures are snapshotted into private slots when the
  `let` runs, so later writes to the enclosing local do not change the closure.
- Calling `f(args)` expands the body at the call site with the captured slots
  and parameter slots bound, so no new ABI is needed. Several calls to the same
  closure are allowed.
- A closure cannot be reassigned, passed as a value, returned, stored in a
  container or struct, or nested inside another closure. Recursive closures are
  not supported. Closures and named function values (E4.1) run on
  `macos-arm64`: the x86-64 image is translated, including the `ud2` trap that
  closes a function-value dispatch chain.
- Only names that were locals before the closure literal are captured; locals
  declared inside the body and the closure parameters shadow them.

### 4.2 `let`, `const` and globals

```sd
let contador = 0;        // mutable local
const LIMITE = 10;       // compile-time constant
let global = 1;          // mutable global (avoid; use sparingly)
```

- `let` declares a **mutable** variable; there is no separate `mut`.
- `const` is evaluated at compile time and only accepts literals/constant expressions;
  it is useful for limits and values; array size is still a literal in v0.1.
- `let` at the top level declares a global; it lives until the end of the program.
- Re-declaring the same name in the same scope is an error.

### 4.3 Structs

```sd
struct User {
  id: u64;
  name: string;
}
```

Fields may be separated by `;` or `,`. A struct may only reference
already declared structs (no forward reference, no self-reference) in v0.1.

### 4.4 `import` and `pub`

```sd
// lib/math.sd
pub fn soma(a: int, b: int) -> int {
  return a + b;
}
```

```sd
// app.sd
import "lib/math.sd";

fn main() {
  print(soma(2, 3));
}
```

- The path is relative to the importing file.
- **Target imports (C7.1):** `import "io/src/io.sd"` first tries
  `io/src/io/<target>.sd`, where `<target>` is `linux`, `windows`, `macos` or
  `bare`, and falls back to `io/src/io.sd`. The target file overrides the
  portable declaration for that host; keep one portable file so the API stays
  documented. If neither exists the compiler reports the target and every
  tried path. The same logical module must resolve to one file: a mixed
  explicit/implicit import that would pick two files is refused as ambiguous.
- `pub` marks declarations visible outside the module. Without `pub`, the declaration is
  private to the module.
- **Namespaces (C7.2):** `import "lib/ns.sd" as na;` names the module `na`
  (without `as`, the alias is the file stem). `na.twice(x)` calls an exported
  function; a function that is not `pub` and a name the module does not declare
  are both refused, with the alias in the diagnostic. A duplicate alias for two
  different files is refused. Unqualified names still resolve through the
  flattened global namespace as a compatibility window; duplicate declaration
  names remain an error, so two modules cannot yet both export the same name.
- The prototype flattens unqualified names into the global namespace; duplicate
  names are an error. `pub` is enforced for qualified calls (and by the code
  generator for unqualified calls). `unsafe fn` entered in R0.5; the module
  whitelist by `seed.toml` is left for R12. While it does not exist, the safety
  boundary is policy, not verification.
- Qualified access to types, `import ... as alias` for re-export and transitive
  package resolution are still later work; `alias.name` is only a function call.

## 5. Statements

### 5.1 Blocks and scopes

```sd
fn main() {
  let a = 1;
  {
    let b = 2;
    print(a + b);
  } // b is destroyed here
  // print(b); // error: b does not exist
}
```

A block `{ ... }` creates a scope. When leaving — by normal flow, `return`,
`break` or `continue` — the resources declared in the scope are destroyed in the
reverse order of declaration.

### 5.2 `if`, `while`, `for`

```sd
if x > 0 {
  print("positivo");
} else if x < 0 {
  print("negativo");
} else {
  print("zero");
}

while x < 10 {
  x = x + 1;
}

for i in 0..10 {
  print(i);
}
```

- The condition of `if` and `while` must be `bool`; there is no integer truthiness.
- `for i in a..b` is half-open: `a` inclusive, `b` exclusive. `a` and `b` are
  evaluated once, before the loop. `i` is read-only in the body.
- `for x in valor` iterates elements: `string` yields `rune`, `bytes` yields `u8`,
  array yields a **copy** of the element (the array must be of copyable
  elements), and a `List` variable yields a **copy** of a one-word element
  (`int`, `bool`, `rune`, a numeric width, `string`). A `List` of non-owning
  structs (no List/string/resource field) also yields a **copy** of the whole
  element; mutating the loop variable does not mutate the list. Owning struct
  elements, resources and enums remain refused because the binding would need
  ownership. The iterable must be a **variable** or a **List field of a local or
  `ref` struct** (`for v in h.l`); a temporary (`for v in make()`) would outlive
  the loop's lifetime rule, so it is refused with the advice to bind it with
  `let` first. A `for k in m` over a `Map` yields the **keys** (`string`) in
  **insertion order**; `for k, v in m` also yields the value: an `int` for the
  current `Map[string,int]`, or a **deep copy of the row** for
  `Map[string,List[T]]` (the binding is overwritten each iteration; mutating it
  does not change the map). Both bindings are fresh copies. The iterable is
  evaluated once. The body may not mutate the iterable it walks: `push`, `pop`,
  `remove_at`, `set`, `l[i] = x` or assignment to the container are refused.
  Mutation through a user function that takes the container by `ref` is not
  detected in this slice.
  It is not possible to reassign the iterable nor to mutate the iterated `bytes`
  inside the body; to mutate, use an explicit index. This avoids semantics
  dependent on iteration order and a hidden O(n) copy.
- `break` exits the innermost loop; `continue` goes to the next iteration.
- Bodies of `if`, `while` and `for` are scopes.

### 5.3 `ref` — borrow during the call

```sd
fn preencher(ref b: bytes, valor: u8) {
  let i = 0;
  while i < len(b) {
    b[i] = valor;
    i = i + 1;
  }
}

fn main() {
  let b = buffer(4);
  preencher(ref b, 65);
  print(b); // AAAA
}
```

- `ref` only appears in a parameter and in the call argument.
- The argument of `ref` must be a variable (not a temporary expression).
- The borrow lasts **only the call**. The borrow of a `ref` parameter
  cannot be returned, stored in struct/array/global, nor passed on
  as a value. Copying the value of a copyable `ref` is permitted; the reference is
  what does not escape.
- Inside the function, `ref` can read, mutate the content (`b[i] = ...`,
  `p.x = ...`) and **reassign** (`b = ...` writes to the caller's variable).
  What cannot be done is move a **resource** out of the `ref` or return the
  borrow.
- `ref` neither moves nor copies; the owner remains the caller and the value is
  destroyed in the caller's scope.
- `ref` is an optimization and a form of mutation. A beginner can ignore it and
  use copy/move; the program remains correct, just slower.

Additional rules (v0.1.1, R0.5):

- two `ref` arguments in the same call cannot point to the same root;
  the checker rejects `f(ref a, ref a)` and `f(ref a, a)`;
- the evaluation order is left to right; assignment evaluates the
  right side before resolving the target;
- reassigning a `ref` parameter that contains a resource destroys the caller's
  old value (closes the file) before storing the new one; if the destructor fails,
  the program dies;
- `ref` to a field/element remains unsupported in v0.1.

### 5.4 `return`, `break`, `continue`

```sd
fn busca(a: [10]int, alvo: int) -> int {
  for i in 0..10 {
    if a[i] == alvo {
      return i;
    }
  }
  return -1;
}
```

The return value is copied (if copyable) or moved (if resource) to the
caller before the destruction of the locals. `return` without a value is only valid in a
`void` function.
### 5.5 `unsafe`

```sd
unsafe {
  let status = peek8(0x1000);
  poke8(0x1000, 0x42);
}
```

- `unsafe` opens a block where `peek8`, `poke8`, `peek64`, `poke64`, `dev_alloc`,
  external C calls and other raw operations are permitted.
- Outside `unsafe`, these operations are a compilation error.
- `unsafe` does not disable the region/bounds checking of safe values that
  enter the block; it only permits the raw operation.
- `unsafe` is not permitted inside `parallel for` (see 5.7).

The function boundary exists: a function that exposes a raw operation is declared
`unsafe fn` and can only be called inside an `unsafe` block. The body of an
`unsafe fn` is an unsafe boundary (raw operations are permitted without an
inner block), but the call site still requires `unsafe`. `unsafe fn` requires
no command-line flag; its callers still need an `unsafe` block.

### 5.5.1 C interoperability (Linux x86-64)

Declare a C symbol with its exact shared-library name. An extern call is
`unsafe` and must appear inside an `unsafe` block or an `unsafe fn`:

```sd
extern fn native_add(left: int, right: int) -> int from "libsample.so.1";

fn main() {
  unsafe { print(native_add(20, 22)); }
}
```

The current boundary supports up to six integer-class arguments of type `int`,
`bool` or `ptr T`, with the same types for returns; an omitted return type means
C `void`. Seed `int` maps to C `int64_t`, `bool` to `_Bool`, and `ptr T` to a C
pointer. Each declaration names the exact library or SONAME loaded by Linux.
Any program with an extern declaration is dynamically linked and needs the
glibc ELF loader plus those shared libraries at runtime. Programs without
extern declarations remain static.

The runtime keeps its per-thread arena and stack-floor slots in the Linux x86-64
`GS` segment, leaving `FS` available for glibc and native libraries that use
thread-local storage. Seed currently owns `GS` for its runtime; native calls
that rely on `GS`-based application state are outside the supported ABI.

The ABI does not yet support floats, strings/bytes, C structs by value,
variadic functions, callbacks, more than six argument registers, or static
native linking. Keep C shims small: expose scalar arguments and opaque integer
handles, and wrap them in a safe Seed API. In a program with extern declarations,
spawned tasks use `pthread_create` and `pthread_detach` through the
`libpthread.so.0` compatibility ABI so glibc gives each task isolated
`FS`-based TLS and runs its native thread cleanup. These dynamic tasks use
libc's default thread stack. Programs without extern declarations keep the
static raw-clone task path. The supported minimum glibc version for dynamic
task executables is not yet certified; the installed consumer matrix must test
the oldest claimed distribution. The compiler does not infer C ownership or
pointer validity; those remain the unsafe caller's responsibility.

### 5.6 `spawn` and `join` — the task is a scope

```sd
fn soma(t: int) -> int {
  return t * (t - 1) / 2;
}

fn main() {
  let a = spawn soma(10);   // task owns a copy of 10
  let b = spawn soma(100);
  print(join(a));           // 45
  print(join(b));           // 4950
  let c = spawn soma(5);    // the end of the scope waits for c
}
```

- `spawn f(args)` evaluates `f` in a task. Arguments **copy** (value) or
  **move** (resource) to the task.
- The result of `spawn` is a `task T` handle. It **is not nameable** in the source,
  is not copyable, cannot go to struct/array/global, is not a parameter nor a
  return. Use `let t = spawn f(...)` when the result is needed. A statement
  `spawn f(...)` is also supported for `int`-returning tasks whose result is
  discarded; those tasks live in a separate scoped pool.
- `join(t)` consumes the handle and returns the result. A second `join` is an error.
- Waiting for a task costs no CPU: the waiter sleeps in the kernel on the task's
  finished flag and the task wakes it as it completes. On Linux x86-64 that is a
  futex; Windows waits on the thread handle and a bare-metal image spins, because
  it has no kernel to sleep in. A round trip costs about 19 µs.
- **Destroying a named task handle is waiting for it**: leaving its lexical
  scope, `return`, `break` or `continue` performs an implicit join. Unhandled
  statement tasks are joined at function return. There is no detached task.
- `task_mark()` records the current scoped-pool size; `task_pending(mark)` counts
  tasks added after that mark; `task_join_last(mark)` waits for and consumes the
  latest such task, returning its `int` result or `-1` when none remain.
  `task_any_ready(mark)` checks without blocking whether one of the tasks after
  the mark has finished.
  `task_join_any(mark)` waits for any task after the mark to finish, removes its
  record from the pool, and returns that task's result; it returns `-1` if the
  pool is empty. While waiting, it sleeps in 1 ms intervals instead of spinning.
  Use a mark created in the same function. Every function joins
  its own unhandled tasks before returning. These low-level operations support
  bounded dispatch libraries; task functions cannot access the scoped pool.
- The task cannot access a mutable global `let`, directly or transitively
  (through calls). `const` is permitted: it is immutable and copied.
- `ref` does not cross the boundary: the borrow lasts the call, and the task is
  another caller.
- `die` inside a task is fatal for the process; there is no unwinding.

Concurrency implementation and its gates are summarized in [DEVELOPMENT.md](DEVELOPMENT.md).

### 5.7 `parallel for` — parallel data with disjoint writes

```sd
fn sq(x: int) -> int {
  return x * x;
}

fn main() {
  let a: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];
  parallel for i in 0..8 {
    a[i] = sq(i);
  }
  let total = 0;
  for i in 0..8 {
    total = total + a[i];
  }
  print(total); // 140
}
```

`parallel for` has the same form as `for`, but the body is restricted:

- it can read any variable from the scope (reads do not contend);
- it can write to `a[i]`, `a[i][j]` or `a[i].campo` when `i` is the **first
  dimension** and is exactly the loop variable — each iteration owns its
  row/element; `a[j][i]` (column) is refused;
- it can declare and mutate local variables of the iteration;
- it **cannot** write to a variable from outside (`total = ...`) nor use an index
  different from `i` in the first dimension (`a[j]`, `a[i + 1]`);
- it **cannot** use `break`, `continue`, `return` nor `unsafe`;
- it **cannot** pass `ref` to a call nor call a function that touches a
  mutable global.

The reduction is done in two phases: the parallel loop writes, a sequential loop
sums. Summing in parallel would require atomics or per-task accumulators.

### 5.8 `enum` and `match`

```sd
enum Shape {
  Point;
  Circle(int);
  Rect(int, int);
}

fn area(s: Shape) -> int {
  match s {
    Shape.Point => { return 0; }
    Shape.Circle(r) => { return r * r; }
    Shape.Rect(w, h) => { return w * h; }
  }
}
```

- Variants are nominal and qualified (`Shape.Circle(3)`); there are no open
  variants.
- `match` is a **statement** and must be exhaustive; `_` covers the rest,
  except when a variant can carry a resource: then every arm must bind it.
- Payload bindings are local variables of the arm. Matching an enum that
  contains a resource **moves** the payload into the arm; the arm owns it and
  destroys it at the end of the arm. A resource-bearing `Result`/`Option`
  cannot be stored in a `let` or assigned — use `match`, `?`, a parameter or
  `return`.
- Recursion only by indirection: `enum Expr { Add(List[Expr]); }` is permitted;
  inline `Variant(Expr)` is rejected.
- An enum is copyable if no reachable payload is `file` or `List`; otherwise
  it is a resource (a `List` payload owns memory).
- A function can return `List[T]`; the caller's `let` owns the data.
  `Result[List[T], E]` is legal: the constructor copies the list into the enum
  and the arm owns it. `?` also supports a `List` success payload.

`Option[T]` and `Result[T,E]` are std enums. `?` in a `Result`/`Option`
expression performs an early return of `Err`/`None` and runs the destructors
of the active scopes. For `Result[A, E]`, a function returning `Result[B, E]`
can propagate the same error even when `A` and `B` differ. Error types must
match exactly. `Option` propagation requires the same complete type.
Using `Result`/`Option` as a loose statement is an error; use `match`,
`?`, `return` or assign.

### 5.5.2 Runtime allocation and reclamation

The runtime has no user-visible `free`; cleanup follows the copy/move and
scope rules above. Internally it is dual-path:

- **Bump arena** for temporaries and for blocks larger than 4 KiB. Every
  allocation has a 16-byte `{size_total, state}` header; leaving a scope runs
  the scope scan, which walks headers from the mark to the cursor and rewinds
  the cursor to the end of the topmost live block (the mark when none
  survived). Dead blocks above a live survivor are reclaimed; live blocks are
  never moved. Hosted tasks reuse a fully dead current segment before carving
  another, and before a grow would exceed the task budget they return older
  segments whose allocations are all dead to the parent free list, releasing
  their budget, so the cap tracks the live working set; a dedicated `mmap`
  segment is carved when the parent arena is full (remaining task segments are
  returned to the parent at task exit).
- **Size-class heap** for explicitly released blocks up to 4 KiB: string
  descriptors and characters, list/Buf/Map backings and small temporary
  buffers. Sixteen classes (16..4096 bytes) are served from per-desk
  lock-free free lists; an empty local list takes one block from the global
  class list under the heap lock (allocating a 64 KiB slab when empty), and a
  task exit splices its local chains back to the global lists. The block's
  class tag sits in the high byte of its header; class 0 is the arena path.
- **Static literals**: a string literal evaluates to a read-only descriptor
  in the data image (category 1, owner 0), not a heap allocation; retain and
  release are no-ops for it. Constructed strings (concat, slices of owned
  strings, conversions) use the heap path with reference counts.

Limitations accepted in this version: blocks larger than 4 KiB still use
the arena, so a loop that ping-pongs two large (>4 KiB) buffers can grow the
segment until the scope scan rewinds; `mem_live()` is a diagnostic of live
charged bytes + open files, not an object count, and explicit heap blocks are
recycled rather than returned to the OS. The `arena-reclaim` gate exercises
both paths (allocation headers, ownership holds/releases, scope scans, and
seventeen deterministic mutants).

## 6. Expressions

### 6.1 Operators

From highest to lowest precedence:

```text
()  []  .  call
unary: - ! ~
* / %
+ -
<< >>
< <= > >=
== !=
&
^
|
&&
||
```

- `&&` and `||` have mandatory short-circuit.
- Integer arithmetic wraps at 64 bits (or at the width of the type, when
  stored). Division or modulo by zero is a defined error (`die`).
- `+` concatenates `string`; for numbers, it adds. **`bytes` concatenation is
  not in the current subset** and `bytes` supports `==`/`!=` only — build the
  result with a `Buf` and `append_bytes`. The reason is layout, not effort: a
  `bytes` descriptor is `{len@0, ptr@8}` while a `string` is `{ptr@0, len@8}`, so
  the string concatenation emitter cannot serve bytes (it used to add the two
  descriptors and print garbage).
- Equality comparisons work for scalars, `string` and `bytes`; arrays/structs are
  not comparable in v0.1. **Ordering (`<`, `<=`, `>`, `>=`)** is defined for
  scalars and for `string` in **byte order** (the first differing byte decides
  and a prefix is less — the rule `../seed-libs`'s `text_cmp` already implemented),
  so a sort reads the operators directly. `bytes` has equality only.
- `~` is bitwise complement; `!` is logical negation.

Order and edges (v0.1.1, R0.5):

- arguments, operands and literal elements are evaluated left to
  right; assignment evaluates the RHS before the target;
- integer division truncates toward zero; `%` follows the sign of the dividend;
  `INT_MIN / -1` wraps in a defined way; division or modulo by zero is `die`;
- shift requires a count `0..63`; outside that it is `die`;
- `f64` follows IEEE-754: `0.0/0.0` is `nan`, `1.0/0.0` is `inf`; `%` on float
  is a compilation error in v0.1;
- float→int out of range, NaN or infinity is `die`; otherwise, it truncates
  toward zero.

### 6.2 Conversions

There is no `as`. Conversions are explicit calls:

```sd
let n = int("42");   // string -> int; die if invalid. Digits with an optional
                     // leading '-' (str(-7) is "-7", so int("-7") parses back);
                     // no spaces or '+' and "" is invalid — it used to be 0.
let b = u8(300);     // truncates to 44 (low bits)
let s = str(b);      // bytes -> string; die if invalid UTF-8
let f = f64(3);      // int -> f64
```

- `int(x)`, `u8(x)`, `u32(x)`, `u64(x)`, `i32(x)`, `f32(x)`, `f64(x)`.
- `str(x)` and `bytes(x)`.
- Numeric conversions of **values** are explicit; there is no implicit coercion
  between `int` and `f64` in operators. To mix, convert.
- **Literals** are polymorphic: an integer literal can initialize any
  numeric type if it fits in the range; outside the range is a compilation
  error. `u8(300)` is an explicit conversion and truncates to `44`.
- A float literal can initialize `f32`/`f64`; the precision lost in `f32` is
  defined rounding.

### 6.3 Calls, indexing and fields

```sd
f(1, 2)
a[i]
p.x
```

- An index out of bounds is a defined error.
- A copyable struct literal may be passed by value as a function argument.
  The constructed temporary lives through the call. A `ref` argument requires
  an existing variable or a permitted view.
- Accessing a nonexistent field is a compilation error.
- Calling with the wrong arity/type is a compilation error.

### 6.4 Composite literals

```sd
let a = [1, 2, 3];
let p = Point { x: 1, y: 2 };
```

- Array literal: the type is inferred from the context or from the first element; the
  length must match the annotation.
- Struct literal: all fields must be provided exactly once.

## 7. Core builtins

Builtins are special functions; they are not methods and cannot be redefined.
The language budget is **29 safe + 7 unsafe**, plus 2 diagnostic builtins
(`mem_live`/`mem_peak`) that do not count in the stable surface. The 35 target
ABI names in §7.1.4 are counted separately in `spec/target-abi.txt`; their
stubs are emitted only in programs that name them. A target name is not part of
the language and must have a portable fallback in the library that uses it.

### 7.1 Safe

| Builtin | Signature | Note |
|---|---|---|
| `print(x)` | `(T) -> void` | borrows; formats by type and adds `\n`; scalars are stable, aggregates are debug; resource is an error |
| `len(x)` | `(string\|bytes\|[N]T) -> int` | borrows; length in bytes/elements (string counts bytes, O(1)) |
| `remove_at(ref l, i)` | `(ref List[R], int) -> R` | moves a resource element out and preserves the remaining order; checked index |
| `byte_at(s, i)` | `(string, int) -> u8` | reads a byte from the string (O(1), checked) |
| `buffer(n)` | `(int) -> bytes` | zero-initialized bytes; scope allocation |
| `clone(x)` | `(T) -> T` | explicit deep copy |
| `str(x)` | `(string\|bytes\|integer\|rune\|bool) -> string` | `bytes` validates UTF-8; integer/rune/bool use canonical format; `str(f64)` is refused |
| `bytes(x)` | `(string) -> bytes` | copies the bytes |
| `int(x)`, `u8(x)`, `u32(x)`, `u64(x)`, `i32(x)`, `f32(x)`, `f64(x)` | `(numeric\|string\|rune) -> type` | explicit conversions; no `as` |
| `rune(x)` | `(int\|string) -> rune` | `rune(65)` or `rune("A")`; invalid scalar is `die` |
| `read_file(path)` | `(string) -> string` | fails with `die` on error |
| `read(f, n)` | `(file, int) -> string` | borrows `f`; up to `n` bytes, `""` at EOF; I/O error is fatal like `read_file`. Bounded incremental reads need a loop until `""` |
| `pid()` | `() -> int` | OS process id; `getpid` on Linux/macOS, `GetCurrentProcessId` on Windows; refused on bare metal |
| `write_file(path, data)` | `(string, string\|bytes) -> void` | fails with `die` |
| `open(path, mode)` | `(string, string) -> file` | modes `"r"`, `"w"`, `"a"`; fails with `die` |
| `try_open(path, mode)` | `(string, string) -> Result[file, string]` | recoverable form; the arm owns the handle |
| `try_read_file(path)` | `(string) -> Result[string, string]` | recoverable read; short `errno` text |
| `try_close(f)` | `(file) -> Result[int, string]` | consumes the handle in both arms; `Ok(0)` or the failure |
| `write(f, data)` | `(file, string\|bytes) -> int` | returns bytes written |
| `close(f)` | `(file) -> void` | idempotent? **no**: second `close` is a defined error |
| `is_open(f)` | `(file) -> bool` | observes the state |
| `file_exists(path)` | `(string) -> bool` | host probe used by the import resolver; `stat` decides whether the path exists, so files, directories and other entries all count (including on Windows) |
| `exit(code)` | `(int) -> void` | terminates the process |
| `die(msg)` | `(string) -> void` | fatal error with message |
| `join(t)` | `(task T) -> T` | waits for the task and moves the result; consumes the handle |

The optional `../seed-libs/net` package parses IPv4 text into a packed integer
and IPv6 text into eight 16-bit groups. `net_ipv6_octets` converts groups into
the 16-byte form accepted by the IPv6 TCP builtins; `net_ipv6_format` produces
canonical compressed text. IPv6 zone identifiers and embedded IPv4 forms are
not supported. IPv6 TCP and UDP accept explicit numeric addresses.
`net_dns_ipv4` resolves A records; `net_dns_ipv6` resolves AAAA records and
returns eight groups. Both accept a four-byte IPv4 or 16-byte IPv6 resolver
address.
`net_dns_ipv4_system` and `net_dns_ipv6_system` follow `files` and `dns` source
order from the `hosts:` line in `/etc/nsswitch.conf` when it is present;
nameservers from `/etc/resolv.conf` are tried in order regardless of address
family. The file source reads `/etc/hosts` on Linux/macOS and
`C:\Windows\System32\drivers\etc\hosts` on Windows. When the Unix resolver files
are absent, system lookup still uses the hosts file and reports that an explicit
resolver is required for DNS. DNS applies `search`, `domain`, `options ndots`,
`timeout` (default 5 seconds, 1..30), and `attempts` (default 2, 1..5).
`net_dns_ipv4_servers` and `net_dns_ipv6_servers` take an explicit resolver list
and work on every target, including Windows. Explicit resolver functions use a
two-second UDP timeout. Other NSS modules/action clauses are not implemented.
Both DNS APIs follow up to eight CNAME aliases. `net_resolve` and `net_resolve6`
return the packed address bytes, or fail as a defined runtime error.
`net_ipv4_octet(ip, i)` extracts one octet for an IPv4 buffer.
`net_dns_ipv4(name, resolver, port)` sends a bounded DNS A query through an
explicit IPv4 or IPv6 resolver; `net_dns_ipv4_system(name)` tries valid
nameservers from `/etc/resolv.conf` in configured order. Both return the first
A answer as a packed integer. The corresponding IPv6 APIs query AAAA records
through either resolver family and return eight 16-bit groups.
The experimental `../seed-libs/http` package reads bounded HTTP/1.0 or 1.1
requests/responses using `Content-Length` or chunked framing, provides
`http_get_ipv4` for one-shot
GET requests to numeric IPv4 hosts; `http_get_host` uses an explicit resolver,
and `http_get` uses `/etc/resolv.conf`. `http_parse_url` validates bounded
HTTP URLs; `http_get_url` follows up to ten same-origin redirects and rejects
cross-origin targets. HTTP reads and writes use a 30-second socket timeout.
The package builds responses and offers
`http_serve_text_once` for one exact-path GET route or
`http_serve_static_text_once` for plain text files beneath a root directory.
`http_routes` plus `http_routes_add` builds a table of up to 256 exact-path GET
routes; later duplicate registrations replace earlier bodies. The application
supplies the accept loop. The one-connection server helpers and
`http_write_all` return `Result` so socket write errors can be handled; the
helper loops over partial writes and applies a 30-second socket I/O timeout.
`http_get_ipv4` and `http_get_host` use IPv4. `http_get_ipv6` and
`http_get_host6` use IPv6; the latter takes an explicit IPv6 DNS resolver.
`http_get` tries system IPv4 resolution/transport first, then IPv6 if that
attempt fails. Search-domain expansion, pipelining, TLS, middleware and
browser automation are unsupported.
`net_try_read` and `net_try_write` return socket errors as values;
`net_try_write` can report a partial write. These packages target the x86-64
Linux runtime.

The experimental `../seed-libs/web` package adds breadth-first IPv4 and
hostname crawlers for quoted, origin-relative HTML `href` paths, with a
caller-provided page limit. `web_crawl_host` accepts an explicit resolver
and `web_crawl` uses `/etc/resolv.conf`; DNS failures are `Result.Err`. It
does not execute JavaScript or follow external hosts.

**Not in the current native subset:** `assert(cond, msg)` and **`str(f64)`** are
*specified elsewhere in this document* but the compiler refuses them, so they
are not in the table above: a name in that table is a name that compiles.
`read(f, n)` is implemented now (bounded incremental reads) and
`read_file`/`try_read_file` remain the whole-file forms. Use `if !cond { die(msg); }` in place of
`assert(cond, msg)` (`str` has an integer
formatter only — it silently produced a wrong string, e.g. `str(3.5)` = "100");
`print(x)` has a float path (its format is declared in §7.1.2 below), so that is the
workaround for floats. Until 2026-11-12 `exit(code)` was in
that list too and all three were counted in `spec/surface.txt`, so `make budget`
reported 26 safe builtins of which several did not exist; `exit(code)` is
**implemented now** (the N7a CLI consumer needs a status other than 0/1) and the
surface lists the **29 implemented** ones. `read(f, n)` and `pid()` were the 28th
and 29th names, added together with the decision and the cap bump recorded in
`spec/budget.json`. `disk_byte` and
`disk_set_byte` exist because the bare-metal target has no kernel and therefore no
filesystem: on that target every file builtin is refused by name, and on the host
target the two disk builtins are refused by name — the block device and the file are
different layers, and each target gets only the one it has.

### 7.1.1a A `Result`/`Option` that owns a file can be kept (N2, A2)

A resource-bearing `Result`/`Option` whose payload is a **file** (or scalars) may be
stored: a local, a struct field, and a call's return value. The binding owns the
handle and the scope drop closes it.

```
fn hold() {
  let r = openit("f");          // owns the handle
  let b = Box { r: openit("g") };  // the field owns it too
}                                 // both closed here; mem_live back to the start
```

Rules that stay: matching such a value by value moves the payload out (the arms own
it, and the local's tag becomes -1 so nothing is closed twice); passing it by value
moves it (`close` in the callee, inert in the caller); a by-value **parameter** of
this type must still be consumed in a top-level `match`, because a `return` inside an
arm leaves before the arm's release; and a payload that is a `List`, `Buf`, `Map` or a
nested resource is still refused, because its drop needs a walk this slice does not
emit (`examples/80_stored_result.sd`, `tests/negative/result_list_bind.sd`).

### 7.1.1 Ownership of builtins

Builtins are the explicit exception to the rule “a resource moves when passed”. The
table below is normative; the checker and the backend must implement it.

| Builtin | Argument ownership | Observation |
|---|---|---|
| `print` | borrows | resource is an error; aggregate is debug |
| `len`, `byte_at` | borrows | does not copy buffer |
| `str`, `bytes`, `clone` | borrows | result is a new value |
| numeric conversions, `rune` | borrows | result is a new value |
| `read_file`, `write_file`, `open`, `try_open`, `try_read_file` | borrow path/mode | the `try_` forms return a result |
| `read`, `write`, `close`, `is_open` | borrows `file` | the file remains the caller's |
| `try_close` | **consumes** the handle | success or failure, the handle is closed and unusable |
| `exit`, `die`, `assert` | borrows | does not move resources |
| `join` | **consumes** the handle | second join is an error |

### 7.1.1b Views of a borrowed buffer

A slice of a buffer that is **borrowed** — a `ref bytes` parameter, or another
view — is a **view**: it points into the caller's memory, copies nothing and
allocates nothing. It is not a value, so it cannot be stored:

```sd
fn field_len(ref b: bytes) -> int {
  return len(b[0..3]);        // a view, consumed in the same expression
}

fn peek(ref b: bytes) { print(b[2..5]); }

fn delegate(ref b: bytes) -> int {
  return field_len(ref b[2..5]);   // a view passed to another ref parameter
}
```

Refused, with a message that names the fix (`seedc: check: a view cannot be
stored ... use it inside the expression, pass it to a ref parameter, or copy it
with clone()`):

- binding it (`let v = b[0..2]`), assigning it, returning it, pushing it into a
  container, or storing it in a struct field;
- passing it to a parameter that is not `ref` — that would need the copy the
  caller was avoiding, so `clone(...)` makes the copy explicit instead.

The rule is the one `ref` already has: a borrow lives only during the call. A
slice of a **local** buffer is still a copy, because a local's data
outlives the expression and a view of it would be a lifetime question the language
does not answer. The consumer is `../seed-libs/scan` (a column scanner: 1000 rows
parsed with `mem_live` unchanged), the same use case Rust's `split`, Go's
`bufio.Scanner`, Swift's `Substring`, Python's `memoryview` and C's `strsep` exist
for.

**Not covered, on purpose (A3, 2026-11-15):**

- **Views exist only for `bytes`.** A slice of a `ref string` is a *copy* (strings are
  immutable), and that is visible in `mem_live` (`examples/81_string_slice_copies.sd`:
  2 bytes allocated inside the callee). There is no "view of a `ref string`" to
  postpone.
- **A view cannot be iterated** (`for c in b[0..3]` is refused: the subset has no byte
  iteration). Workaround: `for i in 0..len(v) { byte_at(v, i) }`, or copy the slice
  with `clone(...)` when an iteration is what the program means.

### 7.1.1c `parallel for ... reduce(v)` (2026-11-15)

```
let total = 0;
parallel for i in 0..n reduce(total) {
  total = total + a[i];
}
```

`reduce` is a **contextual name** in the loop header (like `in`): it adds no keyword
and no type to the budget. The variable must be a declared local `int`, and inside
the body it may be written **only** as `v = v + expr;` — one shape, checked, with the
message naming it. Every other write is refused (`v = v * 2`, `v = 1`, `v = expr + v`
included, so `v + v` cannot slip through). The fold is one `lock add` per iteration,
so `total` is exact; a variable that is not declared as a reduction cannot be written
at all, which is the rule that keeps blocks independent.

### 7.1.2 The `f64` display format

`print(x)` of an `f64` is **display output, not a round-trip**: the integer part,
then `.` and **up to three decimals**, rounded, with trailing zeros trimmed and a
carry into the integer part when the fraction rounds up. It is declared, not
incidental, and `examples/77_f64_format.sd` pins it:

- `0.1` prints `0.1`; `1.0 / 3.0` prints `0.333`; `2.0 / 3.0` prints `0.667`
  (rounded, not truncated).
- `0.05` prints `0.05` and `0.0005` prints `0.001` — the leading zeros of the
  fraction are kept (trimming them once printed `0.5` for `0.05`, a factor of ten).
- `0.9995` prints `1` and `100.9999` prints `101` — the carry reaches the integer
  part (without it, `0.9995` printed `0.1`).
- `0.0` prints `0` and `-0.0` prints `-0`; `nan` and `inf` print themselves.
- **`1.0 / 1000000.0` prints `0`.** This is the honest limit: three decimals is not
  a shortest-round-trip formatter, so an `f64` smaller than `0.0005` is lost.

`str(f64)` is not currently supported; `print` is a display operation and is
not a substitute for a faithful numeric serialization format.

### 7.1.4 Target ABI names (not the language budget)

These names are implemented by the compiler for one target or one instruction
set. They are counted in [`../spec/target-abi.txt`](../spec/target-abi.txt), not
in the §10 budget, and each one must have a portable fallback in the library
that uses it. The end state is that a program imports `std.isa`, `std.os` or
`std.bare` instead of calling these names globally; until that resolver lands,
this table is the reviewed list that keeps the language budget honest.

| Builtin | Signature | Note |
|---|---|---|
| `aesni_encrypt_blocks(states, round_keys)` | `(ref bytes, ref bytes) -> bool` | x86 AES-NI fast path for a 176, 208 or 240 byte schedule (AES-128/192/256); CPUID-gated, mutates a nonempty packed array of 16-byte states on success, otherwise returns false without changing it |
| `clmul64(out, a, b)` | `(ref bytes, int, int) -> bool` | Computes the carryless product of the 64-bit bit patterns `a` and `b` and writes 16 little-endian bytes to `out`; returns false without mutation if the buffer is too short or PCLMULQDQ is unavailable |
| `clmul64x3(out, a0, b0, a1, b1, a2, b2)` | `(ref bytes, int, int, int, int, int, int) -> bool` | Computes three independent carryless products in one PCLMULQDQ dispatch and writes 48 little-endian bytes; false without mutation if the output is too short or the CPU lacks PCLMULQDQ |
| `sar64(x, n)` | `(int, int) -> int` | Arithmetic right shift of the signed 64-bit bit pattern; the shift count uses its low six bits |
| `load64le(data, offset)` / `load64be(data, offset)` | `(bytes, int) -> int` | Bounds-checked unaligned 64-bit load in the named byte order; invalid ranges panic with the usual index error |
| `store64be(data, offset, value)` | `(ref bytes, int, int) -> bool` | Bounds-checked unaligned 64-bit store in big-endian order; returns false without mutation if the eight-byte range does not fit |
| `sqrt(x)` | `(f64) -> f64` | Hardware square root (`sqrtsd`/`fsqrt`); IEEE semantics, so a negative input yields NaN instead of dying. Consumer: the nbody/spectralnorm benchmarks, which previously carried a Newton iteration in user code |
| `xor_bytes3(out, a, b, count)` | `(ref bytes, ref bytes, ref bytes, int) -> bool` | Computes `out[i] = a[i] ^ b[i]` for the first `count` bytes using SSE2 blocks plus a scalar tail; validates all ranges before mutation, allows exact in-place aliasing and rejects partial overlap |
| `gcm_counter_blocks(states, nonce, initial)` | `(ref bytes, ref bytes, int) -> bool` | Fills 16-byte states with a 12-byte nonce and consecutive big-endian 32-bit counters; validates nonce, output size and counter range before mutation |
| `umul128(ref lo, ref hi, a, b)` | `(ref int, ref int, int, int) -> bool` | Writes the low and high 64-bit words of the unsigned 128-bit product of the input bit patterns |
| `xor_bytes16_at(dst, src, offset)` | `(ref bytes, ref bytes, int) -> bool` | Bounds-checked 16-byte XOR from `src[offset..offset+16]` into `dst[0..16]`; x86-64 lowering uses two unaligned 64-bit XORs, returns false without mutation when ranges do not fit |
| `ghash_table_rows_xor_window(acc, scratch, table, table_off, window, window_off, blocks)` | `(ref bytes, ref bytes, ref bytes, int, ref bytes, int, int) -> bool` | Folds `blocks` 16-byte blocks of `window[window_off..]` into `acc`: each block is XORed in and then multiplied by H by the 32-row nibble fold, all inside one dispatch; `blocks = 0` multiplies the current `acc` alone and reads no window, so a single block still costs what the per-block shape cost. Validates before mutation that `acc` and `scratch` hold at least 16 bytes, that `table_off + 8192` fits `table`, that `window_off + blocks*16` fits `window`, and that no two of `acc`, `window` and `table` are the same buffer; otherwise returns false with `acc` and `scratch` byte-identical. `scratch` is neither read nor written: it stays in the signature so the per-block and the window shape share one call form. A *view* that partially overlaps another argument is not detected, as in the shape this replaced |
| `try_read_file_beneath(root, relative)` | `(string, string) -> Result[string, string]` | Linux 5.6+ `openat2` read confined beneath `root`; regular files up to 1 MiB |
| `disk_byte(sector, off)` | `(int, int) -> int` | **bare-metal target only**; one byte of a 512-byte ATA sector (0 ≤ off < 512, else `die`); the sector is cached between calls |
| `disk_set_byte(sector, off, byte)` | `(int, int, int) -> void` | bare-metal only; read-modify-write of one byte, then the sector is written back and flushed |
| `read_dir(path)` | `(string) -> Result[string, string]` | one `name<TAB>size<TAB>kind` line per entry (`kind` is `d` or `f`), `.`/`..` excluded, filesystem order; host only |
| `net_listen(port)` | `(int) -> Result[file, string]` | compatibility form: IPv4 127.0.0.1 |
| `net_listen(address, port)` | `(bytes, int) -> Result[file, string]` | requires exactly four network-order IPv4 octets; `0.0.0.0` accepts on all local interfaces; `SO_REUSEADDR`, backlog 128 |
| `net_udp_bind(address, port)` | `(bytes, int) -> Result[file, string]` | binds a `SOCK_DGRAM` socket on exactly four network-order IPv4 octets (duplicate bind refused); the handle is ready for `recvfrom`/`sendto` |
| `net_udp_bind6(address, port)` | `(bytes, int) -> Result[file, string]` | binds a `SOCK_DGRAM` socket on 16 network-order IPv6 octets (duplicate bind refused) |
| `net_udp_recv_from6(fd, max)` | `(int, int) -> Result[string, string]` | one datagram with an 18-byte peer prefix (16 IPv6 octets + port, network order); `max` is 1..65507 |
| `net_udp_send_to6(fd, payload, address, port)` | `(int, string|bytes, bytes, int) -> Result[int, string]` | sends one datagram to 16 IPv6 octets and port; returns the byte count |
| `net_udp_recv_from(fd, max)` | `(int, int) -> Result[string, string]` | one datagram as a string prefixed with 6 peer bytes (IPv4 in network order + port in network order); `max` is 1..65507 |
| `net_udp_send_to(fd, payload, address, port)` | `(int, string|bytes, bytes, int) -> Result[int, string]` | sends one datagram to the four IPv4 octets and port; returns the byte count |
| `net_listen6(address, port)` | `(bytes, int) -> Result[file, string]` | requires 16 network-order IPv6 octets; IPv6 TCP listener |
| `net_accept(l)` | `(file) -> Result[file, string]` | blocking accept; `EINTR` retries inside the stub; the accepted socket gets `TCP_NODELAY` |
| `net_wait_readable(a, b, ms)` | `(file, file, int) -> Result[int, string]` | Linux `poll(2)` for two listeners; returns readiness bits 1/2, 0 on timeout; timeout is 0..600000 ms |
| `net_dup(f)` | `(file) -> Result[file, string]` | returns a close-on-exec duplicate with independent ownership; both handles share the kernel socket |
| `net_accept_wait(listener, shutdown)` | `(file, file) -> Result[file, int]` | waits for either listener; `Err(-1)` means shutdown is readable, other errors are positive Linux errno values |
| `net_accept_wait_signal(listener, shutdown, signal_fd)` | `(file, file, int) -> Result[file, int]` | also wakes when a Linux `signalfd` is readable; `Err(-1)` means shutdown/signal, other errors are positive Linux errno values |
| `net_connect(port)` | `(int) -> Result[file, string]` | compatibility form: IPv4 loopback connect; connect timeout is 10 seconds |
| `net_connect(address, port)` | `(bytes, int) -> Result[file, string]` | requires exactly four network-order IPv4 octets; 10-second connect timeout; no DNS or TLS |
| `net_connect6(address, port)` | `(bytes, int) -> Result[file, string]` | requires 16 network-order IPv6 octets; 10-second connect timeout; no DNS or TLS |
| `net_read(f, n)` | `(file, int) -> string` | up to `n` bytes; `""` at EOF; an I/O error is fatal, like `read_file` |
| `net_try_read(f, n)` | `(file, int) -> Result[string, string]` | one read of up to `n` bytes; `Ok("")` at EOF; never blocks (zero-timeout poll first), so no data returns `Err` (EAGAIN) and callers that need to wait use `net_wait_readable`; errors and sizes outside 0..1 MiB return `Err` |
| `net_try_write(f, data)` | `(file, string\|bytes) -> Result[int, string]` | one write attempt, retrying `EINTR`; may write only a prefix, so callers must loop |
| `net_set_timeout(f, ms)` | `(file, int) -> Result[int, string]` | sets receive and send timeout on a socket; accepts 1..600000 ms |
| `net_udp_exchange(address, port, payload, max)` | `(bytes, int, bytes, int) -> Result[string, string]` | one IPv4 UDP datagram; `max` is 1..65536; two-second receive timeout; response bytes are opaque and must be read with `byte_at` |
| `net_udp_exchange6(address, port, payload, max)` | `(bytes, int, bytes, int) -> Result[string, string]` | one IPv6 UDP datagram; address must contain 16 octets; same size and timeout limits |
| `net_udp_exchange_timeout(address, port, payload, max, timeout_ms)` | `(bytes, int, bytes, int, int) -> Result[string, string]` | IPv4 variant with receive timeout from 1 to 600000 ms |
| `net_udp_exchange6_timeout(address, port, payload, max, timeout_ms)` | `(bytes, int, bytes, int, int) -> Result[string, string]` | IPv6 variant with receive timeout from 1 to 600000 ms |
| `net_random_u16()` | `() -> Result[int, string]` | two bytes from Linux `getrandom(2)`; used for unpredictable DNS transaction IDs |
| `clock_monotonic_ms()` | `() -> int` | Linux `CLOCK_MONOTONIC` in milliseconds from an unspecified origin; `-1` if the syscall fails; safe in tasks |
| `clock_monotonic_us()` | `() -> int` | Linux `CLOCK_MONOTONIC` in microseconds from an unspecified origin; `-1` if the syscall fails; safe in tasks (Windows: millisecond granularity) |
| `clock_epoch_ms()` | `() -> int` | Unix epoch milliseconds from the host wall clock; `CLOCK_REALTIME` on Linux/macOS and `GetSystemTimeAsFileTime` on Windows; safe in tasks |
| `sleep_ms(ms)` | `(int) -> int` | sleeps for `ms` milliseconds through `nanosleep` on Linux/macOS and `Sleep` on Windows; returns 0; safe in tasks |

### 7.2 Unsafe

| Builtin | Signature | Note |
|---|---|---|
| `peek8(addr)` | `(int) -> u8` | raw memory read |
| `poke8(addr, v)` | `(int, u8) -> void` | raw memory write |
| `peek64(addr)` | `(int) -> u64` | 8-byte read |
| `poke64(addr, v)` | `(int, u64) -> void` | 8-byte write |
| `bytes_ptr(buf)` | `(bytes) -> ptr u8` | address of a buffer's payload |
| `file_fd(f)` | `(file) -> int` | the descriptor behind an open file |
| `syscall(num, a1, a2, a3, a4, a5, a6)` | `(int × 7) -> int` | one trap into the kernel |

`peek`/`poke` are not the final kernel API; they are the minimum to validate MMIO in the
prototype. They reach a fixed 16 KiB window that the program header maps at boot
(`[0x1000,0x5000)`), and a call outside it is a defined runtime failure: they are
not general memory access. The native backend now offers `ptr T` and these four builtins in
`unsafe`, with the same boundary (slice 7d, 2026-11-09); `volatile` and `asm`
remain outside the implementation. The native compiler enforces the boundary
without a flag: the prototype's `--unsafe` requirement is not ported, since
enforcement lives in the checker and the project's module whitelist.

`bytes_ptr(buf)` hands the payload address of byte storage to a syscall or an
external call. Which side of the value cell holds that address depends on where
the pair lives, and the rule is the one the slice emitter already uses for a
base pointer: for a variable (local, global or `ref` parameter) the payload sits
8 bytes *below* the length cell, and for a heap descriptor or a view — the
zero-copy slice of a `ref bytes` — 8 bytes above. The checker therefore accepts
only a variable or a view: a slice that copies materializes a temporary
descriptor released at the end of the statement, and a pointer taken from it
would read dead frame slots.

`syscall` is the boundary the I/O layer needs and the only language addition for
it: the number and the six arguments are the Linux x86-64 calling convention
(`rdi, rsi, rdx, r10, r8, r9`), each argument must be an `int` or a `ptr`, `ref`
is refused, and the result is the value in `rax` — a negative `errno`, because
there is no libc `errno` to consult. The kernel clobbers only `rcx` and `r11`,
so the emitter saves `rcx` (the indexed-address scratch) around the trap and
needs nothing else. A target without that kernel ABI, including bare metal, is
refused at check time. No syscall number is a language name: they are library
constants, and the checker never rewrites a call into one.

### 7.3 Diagnostics (does not count in the budget)

| Builtin | Note |
|---|---|
| `mem_live()` | **live bytes + open files**; it is not an object count |
| `mem_peak()` | peak of the sum above |

`mem_live` is a physical diagnostic measurement: COW/arena can change it without
changing the semantics. Do not use the exact value as an assertion in a concurrent program
or with COW; use the return to baseline. Container accounting enters in
R1 and arena/COW accounting in R5.5.

### 7.4 Std, outside the core budget

`args() -> List[string]` and `read_line()` are std functions, not builtins of the
core; they enter after R1, when `List` exists. They do not count in the budget.
`args()` returns a fresh owned `List[string]` containing `argv[1..]` per call;
its length is bounded only by the host's argument/command-line limit, not by a
language cap. On bare metal there is no process argv, so the list is empty.
`read_line()` reads one line from stdin.

### 7.5 Std containers (R1)

Containers are **intrinsics**: the compiler knows the types and the std
implements them; the user does not declare generics.

```sd
let l = List[int](128); // optional initial capacity; omitted means zero
push(ref l, 1);
let x = get(ref l, 0);
l[0] = x;
let y = l[0];
let m = Map[string, int]();
set(ref m, "a", 1);
let b = Buf();
append_u8(ref b, 65);
```

| Type | Operations | Rule |
|---|---|---|
| `List[T]` | `push(ref l, x)`, `pop(ref l)`, `remove_at(ref l, i)`, `get(ref l, i)`, `set(ref l, i, x)`, `l[i]`, `l[i] = x`, `len(l)` | value with copy when `T` is copyable; resource when `T` is a resource; optional `List[T](capacity)` reserves initial storage |
| `Map[K,V]` | `get(ref m, k)`, `set(ref m, k, v)`, `m[k]`, `m[k] = v`, `has(ref m, k)`, `len(m)`, `key_at(ref m, i)`, `value_at(ref m, i)` | `K` scalar/`string`, `V` copyable; insertion order; **at most 8192 entries** - a `set` beyond that is a defined runtime error (`seedc: Map overflow`), not a silent collision |
| `Buf` | `append_u8(ref b, v)`, `append_bytes(ref b, data)`, `reserve(ref b, n)`, `len(b)`, `bytes(b)` | value with copy; `bytes(b)` returns `bytes` |

- `get` of `List[T]` only exists for copyable `T`; for a resource, use `pop`.
- Indexing a List variable or List field reads a copy of a copyable element.
  Assignment replaces the element with a copy and evaluates its right side
  before its index, once each. A resource element may be borrowed for a call
  using `ref l[i]`; reading it by value is an error. A scalar element may also
  be borrowed for a call (`f(ref l[i])`); the borrow lasts only for that call
  and no other argument of the same call may mention the same List root.
- `m[k]` reads and `m[k] = v` writes a `Map`; both canonicalize to
  `get(ref m, k)` / `set(ref m, k, v)`.
- For a `List` of structs, `l[i].field` reads and `l[i].field = x` writes an
  `int`/`bool` field. The write evaluates the right side before the index and
  bounds-checks the element once. String, bytes, List, Buf, Map, f64, struct and
  file fields of a list element remain refused.
- **C2.1/C2.2:** `List[List[T]]` is supported for `T` scalar, `string` or
  `f64`. Rows are **moved** into the outer list (`push(ref grid, row)`
  invalidates `row`) and the outer list drop releases every inner list;
  `mem_live` returns to the baseline. **C2.2** adds deep-copy reads:
  `let r = grid[i]` materializes an independent copy of the inner list, so
  mutating `r` does not change `grid`; `len(grid[i])` works too. **C2.3** adds
  `grid[i][j] = x` for `int`/`bool` inner elements: the value is evaluated
  first, then the outer index, then the inner index, each bounds-checked once.
  A function may **return** a `List[List[T]]` (the transfer moves the outer
  descriptor with its ownership), and `let g = make_grid()` binds it; assigning
  or copying an existing outer list is still refused. `List[List[T]]` with
  struct/resource elements remains refused.
- **C1.1:** a struct or resource field of type `bytes` occupies two words and
  owns a heap buffer. `len`, `print`, `str` and `write` accept `s.b`, and
  `let c = s.b` performs a deep copy. The field is released on scope exit and
  `mem_live` returns to the baseline. Assigning the field (`s.b = ...`) and
  copying the whole struct (`let s2 = s`) are refused in this slice; rebuild
  the struct instead.
- **C2.4:** `Map[string,List[T]]` stores each value in a hidden per-map
  `List[List[T]]` value store; the Map entry holds its index. `set` moves the
  list into the store (the source is invalidated), `get`/`m[k]` returns a deep
  copy, and map drop releases every stored row. `value_at(ref m, i)` also
  returns a deep copy of the row at that insertion index, and `for k, v` yields
  the key plus a deep copy of the row (one owned binding reused across
  iterations). Copying the Map and returning it by value are refused; to
  duplicate a list-valued Map, rebuild it with `for k, v in m { set(ref copy, k, v); }`
  (each `v` is already a copy). Replacing a key leaves the old row until the
  scope ends (bounded semantics).

- `push` of a resource moves; the source becomes invalid. `pop` and `remove_at`
  move out. `remove_at` compacts the list without changing the order of the
  remaining elements. `set` still requires a copyable element.
- A List of resources moves when assigned, returned, placed in a field or
  passed by value. A moved List cannot be reused or cloned. An element borrowed
  with `ref l[i]` stays borrowed only for the call; another argument of that
  call cannot access the same List root.
- `Map` of a resource and a `bytes` key are outside v0.1.
- Iteration is `len` + `get`/`pop`; `Map` uses `key_at`/`value_at` in insertion
  order. There is no iterator protocol in R1.
- Containers require heap; freestanding uses a fixed variant after R1.
- The copy is deep in the prototype; COW is R5.5, without changing the semantics.
## 8. Memory semantics in one page

1. `let b = buffer(16)` creates a `bytes` value owning the buffer.
2. When leaving the scope, `b` is destroyed. There is no `free`.
3. `let c = b` **copies** (bytes are copyable). `c` and `b` are independent.
4. `let f = open("x", "w")` creates a **resource**. `let g = f` **moves**; `f`
   stops being usable.
5. `f(ref b)` **borrows** `b` during the call; it does not copy, does not move, does not
   permit escape.
6. `return b` copies (bytes) or moves (resource) to the caller; the other locals
   are destroyed.
7. `unsafe { poke8(...) }` is the only way to touch raw memory; outside it,
   everything is checked.

Builtins follow the same rule with an explicit exception: they borrow
resources (`write(f)`, `close(f)`) instead of moving; `join` consumes the handle.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the implementation and safety gates.

## 9. Errors

- Syntax/type errors: message with file, line, column, symbol and,
  when possible, what was expected.
- Safe runtime errors: `index out of bounds`, `use of moved value`,
  `file is closed`, `division by zero`, `out of memory`, `invalid UTF-8`,
  `stack overflow`, `invalid float conversion`, `I/O error or file too large`,
  `Map overflow`.
- A failed write is a defined error: every `print` path checks the result of the
  write, so writing to a full device or a closed descriptor exits 1 with
  `seedc: I/O error or file too large` instead of dropping the output and
  reporting success. Partial writes and interrupted writes are retried, and a
  write that makes no progress is treated as an error. `make runtime-limits`
  checks the defined failure behavior.
- Exhausting the stack is a defined fatal error, not SIGSEGV; the limit is documented
  and the backend uses a guard page.
- `die(msg)` and `exit(code)` terminate the process; there is no `catch`/unwind in
  v0.1.
- Recoverable errors use `Result`/`Option` values and `match`, not exceptions.
  `?` propagates a result while preserving scope cleanup.

## 10. Concept budget (v0.1)

| Dimension | Budget | Current |
|---|---:|---:|
| Keywords | ≤ 23 | 23 |
| Data type names | ≤ 12 | 12 (`int i32 u32 u64 u8 f32 f64 bool rune string bytes file`) |
| Safe builtins | = 29 | 29 |
| Target ABI names | ≤ 45 | 45 (`spec/target-abi.txt`) |
| Unsafe builtins | ≤ 7 | 7 (`peek8 peek64 poke8 poke64 bytes_ptr file_fd syscall`) |
| Diagnostic builtins | ≤ 2 | 2 (`mem_live`, `mem_peak`) |
| Type forms | ≤ 8 | array, struct, enum, `ref`, `void`, `task` (not nameable), type with parameters (std), `fn(T,...) -> R` (E4) |
| Memory rules | 1 | copy/move/borrow/scope |
| Module forms | 1 | `import` + `pub` |
| Fatal error forms | 2 | `die`, `exit` |

The Seed program [`../tests/gates/concept_budget.sd`](../tests/gates/concept_budget.sd)
counts the reviewed baseline `spec/surface.txt` and the target ABI baseline
`spec/target-abi.txt`, and fails if either budget overflows or if a name appears
in both. Target ABI names do not enter the language budget. Std types
(`List`, `Map`, `Buf`) have their own row and do not count as core types.
R1 added **one type form** (type with parameters) for the std,
raising the budget of forms from 5 to 6; R2 added **enum**, raising it
to 7. The consumer is `seedc`, and the reasoning is in the `R1_DECISION` and
`R2_DECISION` records. The gate
[`../tests/gates/doc_consistency.sd`](../tests/gates/doc_consistency.sd) keeps this
table, the grammar and `spec/budget.json` coherent.

## 11. Complete example

```sd
// Reads a file, counts lines and writes the result.
import "lib/text.sd";

struct Contagem {
  linhas: int;
  bytes: int;
}

fn contar(texto: string) -> Contagem {
  let linhas = 1;
  for r in texto {
    if r == '\n' {
      linhas = linhas + 1;
    }
  }
  return Contagem { linhas: linhas, bytes: len(texto) };
}

fn main() {
  let texto = read_file("entrada.txt");
  let c = contar(texto);
  print("linhas: " + str(c.linhas));
  write_file("saida.txt", "linhas: " + str(c.linhas));
}
```

`for r in texto` iterates runes; for binary operations, use `byte_at(texto, i)`
or convert with `bytes(texto)`.

## 12. Not in the core

- User-defined generics, traits, closures, methods and inheritance.
- Exceptions, unwinding, `async`/`await`, `defer`, channels, cancellation and
  detached tasks.
- Inline assembly and `volatile` access. Raw pointer and MMIO operations are
  available only through the documented `unsafe` surface.
- Architectures other than x86-64, and cross-compilation between architectures.
  Within x86-64 the compiler emits the container the mode word selects: a
  static Linux ELF by default, a PE/COFF image for `windows` and
  `windows-gui`, and a bootable MBR image for `bare`.
- A standard-library handle for interactive stdin/stdout. `args()` and file
  operations are available through the shipped interface/libraries.

The implementation may also lag the normative contract in individual areas;
the gates listed in [DEVELOPMENT.md](DEVELOPMENT.md) define what is verified.
