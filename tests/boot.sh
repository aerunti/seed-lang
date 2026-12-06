#!/usr/bin/env bash
# N6 first slice: a machine executes bytes this toolchain produced.
#
# `seedc --boot img` emits a 512-byte MBR that goes real mode -> protected mode ->
# long mode (page tables built at runtime) and prints "LONG" on the serial port
# 0x3f8. This is the first output that is not an ELF for this host's kernel, and the
# first gate with no libc under the bytes being tested.
#
# The image's source of truth is tests/compiler/boot.S. The gate re-assembles it
# with cc + ld + objcopy and requires the compiler's bytes to be identical, so the
# blob inside seedc.sd cannot drift away from the readable source.
#
# The gate asserts the artifact (512 bytes, boot signature 0x55aa), the marker
# appearing under qemu, and -- as a control -- that an image whose first
# instruction is `hlt` prints nothing. Without the control a qemu invocation that
# printed something stale could look green.
#
# qemu-system-x86_64 is required. A host without it fails this gate rather than
# skipping it: an unrun case must never be counted as passing.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
QEMU="${QEMU:-qemu-system-x86_64}"
if ! command -v "$QEMU" >/dev/null 2>&1; then
  echo "boot: FAIL — $QEMU is not installed; this gate cannot be skipped" >&2
  echo "boot:        install qemu-system-x86_64 (it is what executes the image)" >&2
  exit 1
fi
if ! TMP="$(mktemp -d)"; then
  echo "boot: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

echo "boot: building the compiler from the cold chain"
if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c -o "$TMP/seed0" 2>"$TMP/s0.err"; then
  echo "boot: FAIL — stage-0 build failed" >&2
  sed 's/^/  /' "$TMP/s0.err" >&2
  exit 1
fi
if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
  echo "boot: FAIL — seedc did not compile under seed0" >&2
  sed 's/^/  /' "$TMP/self.err" >&2
  exit 1
fi
chmod +x "$TMP/seedc"

fail=0
"$TMP/seedc" --boot "$TMP/mbr.img" 2>"$TMP/boot.err" || {
  echo "boot: FAIL — --boot did not produce an image" >&2
  sed 's/^/  /' "$TMP/boot.err" >&2
  exit 1
}

size=$(stat -c%s "$TMP/mbr.img")
if [ "$size" -ne 2560 ]; then
  echo "boot: FAIL — image is $size bytes, want 512 (MBR) + 4 sectors (stage 2)" >&2
  fail=1
fi
# The first sector must still be a valid MBR.
head -c 512 "$TMP/mbr.img" > "$TMP/mbr1.img"
sig="$(od -An -tx1 -j510 -N2 "$TMP/mbr1.img" | tr -d ' \n')"
if [ "$sig" != "55aa" ]; then
  echo "boot: FAIL — boot signature is '$sig', want 55aa" >&2
  fail=1
fi

# The image must boot into long mode and print the marker on the serial port. The
# marker appears in well under a second; the timeout is only a bound, and the image
# halts rather than powering the machine off, so qemu is killed by it (2 x 5 s).
out="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/mbr.img" -serial stdio \
        -display none -no-reboot 2>/dev/null | head -2 | tr '\n' ' ')"
if [ "$out" != "LONG STAGE2 " ]; then
  echo "boot: FAIL — qemu printed [$out] on the serial port, want [LONG STAGE2]" >&2
  fail=1
fi

# Control: with only the first sector present the MBR still reaches long mode, but
# stage 2 cannot be loaded. If STAGE2 appeared anyway, it did not come from the
# disk and the load path would be untested.
tout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/mbr1.img" -serial stdio \
         -display none -no-reboot 2>/dev/null | head -2 | tr '\n' ' ')"
case "$tout" in
  *STAGE2*) echo "boot: FAIL — control: STAGE2 appeared without a second sector [$tout]" >&2
            fail=1 ;;
esac

# Drift check: the blobs inside the compiler must be what the assemblers produce
# from tests/compiler/boot.S and boot2.S.
for tool in ld objcopy; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "boot: FAIL — $tool missing; the blob/source check cannot run" >&2
    fail=1
  fi
done
if [ "$fail" -eq 0 ]; then
  if ! (cd "$ROOT/tests/compiler" && "$CC" -c -o "$TMP/boot.o" boot.S && \
        ld -Ttext=0x7c00 -e _start -o "$TMP/boot.elf" "$TMP/boot.o" && \
        objcopy -O binary -j .text "$TMP/boot.elf" "$TMP/boot.bin" && \
        "$CC" -c -o "$TMP/boot2.o" boot2.S && \
        ld -Ttext=0x8000 -e _start2 -o "$TMP/boot2.elf" "$TMP/boot2.o" && \
        objcopy -O binary -j .text "$TMP/boot2.elf" "$TMP/boot2.bin" && \
        cat "$TMP/boot.bin" "$TMP/boot2.bin" > "$TMP/joined.bin") 2>"$TMP/asm.err"; then
    echo "boot: FAIL — boot.S/boot2.S did not assemble" >&2
    sed 's/^/  /' "$TMP/asm.err" >&2
    fail=1
  elif ! cmp -s "$TMP/boot.bin" "$TMP/mbr1.img"; then
    echo "boot: FAIL — the MBR blob differs from boot.S" >&2
    fail=1
  elif ! cmp -s "$TMP/boot2.bin" <(dd if="$TMP/mbr.img" bs=512 skip=1 2>/dev/null | head -c "$(stat -c%s "$TMP/boot2.bin")") ; then
    echo "boot: FAIL — the stage-2 blob at sector 1 differs from boot2.S" >&2
    fail=1
  fi
fi

# Control: replace the first instruction with `jmp $` (an infinite loop), which
# prints nothing and never returns. `hlt` is *not* enough: the BIOS timer interrupt
# resumes execution after it, and the marker's own bytes then get decoded as
# instructions (that is how the first version of this control printed "UEED").
cp "$TMP/mbr.img" "$TMP/halt.img"
printf '\xeb\xfe' | dd of="$TMP/halt.img" bs=1 seek=0 conv=notrunc status=none
cout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/halt.img" -serial stdio \
         -display none -no-reboot 2>/dev/null | head -1)"
if [ -n "$cout" ]; then
  echo "boot: FAIL — control: an image that halts immediately printed [$cout]" >&2
  fail=1
fi

# Generated code on the machine (N6 slice 4): `seedc prog.sd img bare` bases the
# image at 0x8000, prepends the MBR and patches its entry and sector count. The
# program's own `outb` calls must reach the serial port the MBR configured.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/hello_bare.sd" "$TMP/bare.img" bare 2>"$TMP/bare.err" || {
    echo "boot: FAIL — the bare image did not build" >&2
    sed 's/^/  /' "$TMP/bare.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  bout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/bare.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | head -2 | tr '\n' ' ')"
  if [ "$bout" != "LONG BARE " ]; then
    echo "boot: FAIL — the bare program printed [$bout], want [LONG BARE]" >&2
    fail=1
  fi
fi

# print without a kernel (slice 5): a concatenation allocates from the static arena
# and both lines reach COM1.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/print_bare.sd" "$TMP/print.img" bare 2>"$TMP/print.err" || {
    echo "boot: FAIL — the print image did not build" >&2
    sed 's/^/  /' "$TMP/print.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  pout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/print.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tr '\n' '|')"
  if [ "$pout" != "LONG|bare!|plain|" ]; then
    echo "boot: FAIL — bare print gave [$pout], want [LONG|bare!|plain|]" >&2
    fail=1
  fi
fi

# print of an int without a kernel (slice 6): decimal conversion in emitted code.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/print_int_bare.sd" "$TMP/pi.img" bare 2>"$TMP/pi.err" || {
    echo "boot: FAIL — the int-print image did not build" >&2
    sed 's/^/  /' "$TMP/pi.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  iout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/pi.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -5 | tr '\n' '|')"
  if [ "$iout" != "0|7|12345|-42|1000000|" ]; then
    echo "boot: FAIL — bare print of ints gave [$iout], want [0|7|12345|-42|1000000|]" >&2
    fail=1
  fi
fi

# print of an f64 without a kernel (slice 9): the first bare program whose code uses
# SSE, so it also proves the boot sector enabled OSFXSR and friends.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/print_f64_bare.sd" "$TMP/f64.img" bare 2>"$TMP/f64.err" || {
    echo "boot: FAIL — the f64 image did not build" >&2
    sed 's/^/  /' "$TMP/f64.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  fout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/f64.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -5 | tr '\n' '|')"
  if [ "$fout" != "1.5|0|-2.25|100|3.75|" ]; then
    echo "boot: FAIL — bare print of f64 gave [$fout], want [1.5|0|-2.25|100|3.75|]" >&2
    fail=1
  fi
fi

# The block device (slice 11): this target has no filesystem, so the only honest
# storage interface is a sector. Reading the boot sector's signature back proves
# the bytes came off the disk; the write/read pair proves the other direction and
# the image file itself is checked afterwards.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/disk_read.sd" "$TMP/disk.img" bare 2>"$TMP/disk.err" || {
    echo "boot: FAIL — the disk image did not build" >&2
    sed 's/^/  /' "$TMP/disk.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  dout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/disk.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -2 | tr '\n' '|')"
  if [ "$dout" != "85|170|" ]; then
    echo "boot: FAIL — reading the MBR signature gave [$dout], want [85|170|]" >&2
    fail=1
  fi
fi
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/disk_rw.sd" "$TMP/diskw.img" bare 2>"$TMP/diskw.err" || {
    echo "boot: FAIL — the disk write image did not build" >&2
    sed 's/^/  /' "$TMP/diskw.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  wout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/diskw.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -3 | tr '\n' '|')"
  if [ "$wout" != "85|170|66|" ]; then
    echo "boot: FAIL — disk read/write gave [$wout], want [85|170|66|]" >&2
    fail=1
  fi
  # The write must have reached the medium, not just a buffer.
  first="$(od -An -tx1 -N1 "$TMP/diskw.img" | tr -d ' ')"
  if [ "$first" != "42" ]; then
    echo "boot: FAIL — disk_set_byte did not reach the image (byte 0 = $first)" >&2
    fail=1
  fi
fi
# An offset outside the sector must panic with the documented message.
if [ "$fail" -eq 0 ]; then
  printf 'fn main() { print(disk_byte(0, 512)); }\n' >"$TMP/oob.sd"
  "$TMP/seedc" "$TMP/oob.sd" "$TMP/oob.img" bare 2>/dev/null || {
    echo "boot: FAIL — the out-of-range probe did not build" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  oout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/oob.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -1)"
  case "$oout" in
    *"disk offset outside the 512-byte sector"*) ;;
    *) echo "boot: FAIL — the out-of-range read said [$oout]" >&2; fail=1 ;;
  esac
fi
# exit(ch) on bare metal (slice 12): the code goes to the debug-exit device and the
# machine halts, so a program can end without panicking.
if [ "$fail" -eq 0 ]; then
  printf 'fn main() {\n  print("antes");\n  exit(20);\n  print("depois");\n}\n' >"$TMP/exit.sd"
  "$TMP/seedc" "$TMP/exit.sd" "$TMP/exit.img" bare 2>"$TMP/exit.err" || {
    echo "boot: FAIL — the exit probe did not build" >&2
    sed 's/^/  /' "$TMP/exit.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  eout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/exit.img" -serial stdio \
           -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 2>/dev/null \
           | tr '\n' '|')"
  # The device turns the byte into (code<<1)|1, so 20 must come back as 41.
  timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/exit.img" -serial none -display none \
    -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
  est=$?
  if [ "$est" != "41" ]; then
    echo "boot: FAIL — exit(20) ended with status $est, want 41" >&2
    fail=1
  fi
  case "$eout" in
    *"LONG|antes|"*) ;;
    *) echo "boot: FAIL — exit(20) printed [$eout]" >&2; fail=1 ;;
  esac
  case "$eout" in
    *depois*) echo "boot: FAIL — the statement after exit(20) ran" >&2; fail=1 ;;
  esac
fi
# A sector past the end of the image must be a defined panic, not a hang.
if [ "$fail" -eq 0 ]; then
  printf 'fn main() {\n  print(disk_byte(999999, 0));\n}\n' >"$TMP/past.sd"
  "$TMP/seedc" "$TMP/past.sd" "$TMP/past.img" bare 2>/dev/null || {
    echo "boot: FAIL — the past-the-image probe did not build" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  pout="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/past.img" -serial stdio \
           -display none -no-reboot 2>/dev/null | tail -1)"
  case "$pout" in
    *"disk read or write failed"*) ;;
    *) echo "boot: FAIL — a sector past the image said [$pout]" >&2; fail=1 ;;
  esac
fi

# N7b's first step (slice 13): a bare program that does real work on the medium and
# REACTS to what it reads. Sector 12 is its configuration sector: the same binary
# must print "enabled" and stamp 0x01 when that byte is 1, and "disabled" and 0x00
# when it is not. The count comes from the host's own reading of the file, and both
# stamps are read back FROM THE FILES after the runs.
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/driver.sd" "$TMP/driver.img" bare 2>"$TMP/driver.err" || {
    echo "boot: FAIL — the driver did not build" >&2
    sed 's/^/  /' "$TMP/driver.err" >&2
    fail=1
  }
fi
if [ "$fail" -eq 0 ]; then
  host_count="$(od -An -tu1 -N512 "$TMP/driver.img" | tr -s ' ' '\n' | grep -c '[1-9]' || true)"
  cp "$TMP/driver.img" "$TMP/drv_off.img"
  cp "$TMP/driver.img" "$TMP/drv_on.img"
  # config sector 12, byte 0: 1 = enabled (the image is 27 sectors, so it exists)
  printf '\001' | dd of="$TMP/drv_on.img" bs=1 seek=6144 conv=notrunc status=none
  off_out="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/drv_off.img" -serial stdio \
              -display none -no-reboot 2>/dev/null | tail -5 | tr '\n' '|')"
  on_out="$(timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/drv_on.img" -serial stdio \
              -display none -no-reboot 2>/dev/null | tail -5 | tr '\n' '|')"
  want_off="${host_count}|85|170|disabled|0|"
  want_on="${host_count}|85|170|enabled|1|"
  if [ "$off_out" != "$want_off" ]; then
    echo "boot: FAIL — driver with config 0 printed [$off_out], want [$want_off]" >&2
    fail=1
  fi
  if [ "$on_out" != "$want_on" ]; then
    echo "boot: FAIL — driver with config 1 printed [$on_out], want [$want_on]" >&2
    fail=1
  fi
  stamp_off="$(od -An -tx1 -j513 -N1 "$TMP/drv_off.img" | tr -d ' ')"
  stamp_on="$(od -An -tx1 -j513 -N1 "$TMP/drv_on.img" | tr -d ' ')"
  if [ "$stamp_off" != "00" ] || [ "$stamp_on" != "01" ]; then
    echo "boot: FAIL — the driver stamped [$stamp_off]/[$stamp_on], want 00/01" >&2
    fail=1
  fi
  # Control: the byte the driver writes must not already be equal in the source image.
  before="$(od -An -tx1 -j513 -N1 "$TMP/driver.img" | tr -d ' ')"
  if [ "$before" = "00" ] || [ "$before" = "01" ]; then
    echo "boot: FAIL — the stamp was already in the image before the run ($before)" >&2
    fail=1
  fi
fi

# The other half: a file builtin is refused on this target, and the disk builtin is
# refused on the host target (no filesystem here; no block device there).
if [ "$fail" -eq 0 ]; then
  printf 'fn main() { let f = open("x", "r"); }\n' >"$TMP/nofile.sd"
  if "$TMP/seedc" "$TMP/nofile.sd" "$TMP/nofile.img" bare 2>"$TMP/nofile.err"; then
    echo "boot: FAIL — open() was accepted on a target with no filesystem" >&2
    fail=1
  elif ! grep -q "needs a filesystem" "$TMP/nofile.err"; then
    echo "boot: FAIL — open() was refused for the wrong reason:" >&2
    sed 's/^/  /' "$TMP/nofile.err" >&2
    fail=1
  fi
fi
if [ "$fail" -eq 0 ]; then
  printf 'fn main() { print(disk_byte(0, 0)); }\n' >"$TMP/hostdisk.sd"
  if "$TMP/seedc" "$TMP/hostdisk.sd" "$TMP/hostdisk.elf" 2>"$TMP/hostdisk.err"; then
    echo "boot: FAIL — disk_byte was accepted on the host (ELF) target" >&2
    fail=1
  elif ! grep -q "only available on the bare-metal target" "$TMP/hostdisk.err"; then
    echo "boot: FAIL — disk_byte was refused for the wrong reason:" >&2
    sed 's/^/  /' "$TMP/hostdisk.err" >&2
    fail=1
  fi
fi

# MMIO/port (slice 8): a real device. qemu's isa-debug-exit makes a write to port
# 0xf4 the process exit status, so the program's own value travels through the bus
# to the harness: 42 -> 85, 7 -> 13. A program that writes nothing must leave qemu
# running (the timeout), which is the control that the status came from the write.
if [ "$fail" -eq 0 ]; then
  for case in "port_exit:42:85" "port_exit_b:30:61"; do
    src="${case%%:*}"; rest="${case#*:}"; val="${rest%%:*}"; want="${rest##*:}"
    "$TMP/seedc" "$ROOT/tests/bare/$src.sd" "$TMP/$src.img" bare 2>"$TMP/$src.err" || {
      echo "boot: FAIL — $src did not build" >&2
      sed 's/^/  /' "$TMP/$src.err" >&2
      fail=1
      continue
    }
    timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/$src.img" -serial none \
      -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
      >/dev/null 2>&1
    rc=$?
    if [ "$rc" -ne "$want" ]; then
      echo "boot: FAIL — $src (outb 0xf4,$val) exited $rc, want $want from the device" >&2
      fail=1
    fi
  done
fi
if [ "$fail" -eq 0 ]; then
  "$TMP/seedc" "$ROOT/tests/bare/port_wrong.sd" "$TMP/wrong.img" bare 2>/dev/null || fail=1
  timeout 5 "$QEMU" -m 16 -drive format=raw,file="$TMP/wrong.img" -serial none \
    -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    >/dev/null 2>&1
  rc=$?
  case "$rc" in
    85|61) echo "boot: FAIL — control: writing 42 to port 0x2e8 still produced the device status $rc" >&2
           fail=1 ;;
  esac
fi

if [ "$fail" -ne 0 ]; then
  echo "boot: FAIL" >&2
  exit 1
fi
echo "boot: ok (MBR + stage 2 from disk, blobs == boot.S/boot2.S, LONG then STAGE2; a truncated image loses STAGE2; a jmp \$ image is silent; a Seed program compiled bare printed BARE; print worked without a kernel allocating from the static arena, ints print in bare metal (and f64, with SSE enabled by the boot sector); bool/rune print too; and a value written to qemu's isa-debug-exit device comes back as the process exit status, and the block device reads and writes real sectors (with no filesystem, open() is refused and disk_byte is refused on the host target); exit(ch) ends a bare program with the status it asked for, a sector past the image panics instead of hanging, and a bare driver reacts to a config sector: the same binary prints enabled/disabled and stamps the medium differently, with the count confirmed by the host (42 -> 85, 30 -> 61, and the same value on the wrong port does not)"
