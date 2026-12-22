// Minimal Swift/C bridge smoke for a Seed ios-simulator-arm64 dylib.
import Darwin

func loadAndCall(_ path: String) -> (Int64, Int64) {
  guard let h = dlopen(path, RTLD_NOW) else {
    print("dlopen failed: \(String(cString: dlerror()))")
    exit(1)
  }
  guard let addSym = dlsym(h, "seed_add"),
        let mulSym = dlsym(h, "seed_mul") else {
    print("dlsym failed")
    exit(2)
  }
  if dlsym(h, "seed_missing") != nil {
    print("unexpected symbol seed_missing")
    exit(3)
  }
  typealias AddFn = @convention(c) (Int64, Int64) -> Int64
  typealias MulFn = @convention(c) (Int64, Int64) -> Int64
  let addFn = unsafeBitCast(addSym, to: AddFn.self)
  let mulFn = unsafeBitCast(mulSym, to: MulFn.self)
  let add = addFn(20, 22)
  let mul = mulFn(6, 7)
  dlclose(h)
  return (add, mul)
}

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/libseedios.dylib"
let first = loadAndCall(path)
let second = loadAndCall(path)
if first.0 != 42 || first.1 != 42 || second.0 != 42 || second.1 != 42 {
  print("bad results: \(first) \(second)")
  exit(4)
}
print("ios-swift-bridge add=\(first.0) mul=\(first.1) reopen=\(second.0) missing=0")
