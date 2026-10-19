#!/usr/bin/env bash
# ==========================================================================
# build_rtos.sh -- build the 5-SIPP-ESR FreeRTOS demo into a $readmemh IMEM hex.
#
# Compiles the FreeRTOS kernel + RISC-V port + 5-SIPP-ESR BSP + demo app, links
# with bsp/five_sipp_esr.ld, and emits build/rtos.hex (one 32-bit word per line).
# ==========================================================================
set -euo pipefail
cd "$(dirname "$0")"

# FreeRTOS-Kernel is a fetched dependency (not vendored). Clone the RISC-V-capable
# kernel on first use; only the generic kernel + GCC/RISC-V port are compiled below.
if [ ! -d FreeRTOS-Kernel ]; then
  echo "Fetching FreeRTOS-Kernel (first run)..."
  if command -v git > /dev/null 2>&1; then
    git clone --depth 1 https://github.com/FreeRTOS/FreeRTOS-Kernel.git
  else
    # no git (e.g. a minimal container): fetch the same default-branch snapshot
    # as a tarball
    python3 - <<'PY'
import io, tarfile, urllib.request
url = "https://codeload.github.com/FreeRTOS/FreeRTOS-Kernel/tar.gz/refs/heads/main"
data = urllib.request.urlopen(url, timeout=120).read()
with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as t:
    top = t.getnames()[0].split("/")[0]
    t.extractall(".")
import os; os.rename(top, "FreeRTOS-Kernel")
PY
  fi
fi

TC="${RISCV_TC:-}"
if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv-none-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-$TC/riscv-none-elf-objdump}"
  SIZE="${SIZE:-$TC/riscv-none-elf-size}"
elif [[ -n "$TC" && -x "$TC/riscv32-unknown-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv32-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv32-unknown-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-$TC/riscv32-unknown-elf-objdump}"
  SIZE="${SIZE:-$TC/riscv32-unknown-elf-size}"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv64-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv64-unknown-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-$TC/riscv64-unknown-elf-objdump}"
  SIZE="${SIZE:-$TC/riscv64-unknown-elf-size}"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv-none-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv-none-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-riscv-none-elf-objdump}"
  SIZE="${SIZE:-riscv-none-elf-size}"
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv32-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv32-unknown-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-riscv32-unknown-elf-objdump}"
  SIZE="${SIZE:-riscv32-unknown-elf-size}"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv64-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv64-unknown-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-riscv64-unknown-elf-objdump}"
  SIZE="${SIZE:-riscv64-unknown-elf-size}"
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv64-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv64-elf-objcopy}"
  OBJDUMP="${OBJDUMP:-riscv64-elf-objdump}"
  SIZE="${SIZE:-riscv64-elf-size}"
else
  echo "ERROR: RISC-V GCC toolchain not found. Set RISCV_TC or ensure riscv-none-elf-gcc / riscv32-unknown-elf-gcc is in PATH." >&2
  exit 1
fi

K=FreeRTOS-Kernel
PORT=$K/portable/GCC/RISC-V
CHIP=$PORT/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions

# Optional negative-control build:  build_rtos.sh neg  -> build/rtos_neg.hex
VARIANT="${1:-}"
XDEF=""; OUTBASE="rtos"
if [ "$VARIANT" = "neg" ]; then
  XDEF="-DNEG_NO_TICK"; OUTBASE="rtos_neg"
  echo "== NEGATIVE CONTROL build (tick disabled) =="
fi

mkdir -p build

# rv32imac (5-SIPP-ESR is RV32IMAC); ilp32 ABI; freestanding; no relax so gp/la
# and the .data LMA stay put for our hand-rolled crt0.
# C library headers: newlib when the toolchain has it, otherwise picolibc (e.g.
# Ubuntu's gcc-riscv64-unknown-elf + picolibc-riscv64-unknown-elf). The image
# itself links with -nostdlib (bsp/libc_stubs.c).
SPECS=""
if ! "$GCC" -print-file-name=libgloss.a | grep -q / && "$GCC" -print-file-name=picolibc.specs | grep -q /; then
  SPECS="--specs=picolibc.specs"
fi

CFLAGS="$SPECS -march=rv32imac_zicsr_zifencei -mabi=ilp32 -Os -g \
  -ffunction-sections -fdata-sections -fno-builtin -fno-pic \
  -Wall -Wextra -Wno-unused-parameter \
  -I bsp -I app \
  -I $K/include -I $PORT -I $CHIP"

ASFLAGS="-march=rv32imac_zicsr_zifencei -mabi=ilp32 -I $PORT -I $CHIP -I bsp"

SRCS_C="
  $K/tasks.c $K/queue.c $K/list.c $K/timers.c
  $K/portable/MemMang/heap_4.c
  $PORT/port.c
  bsp/bsp.c
  bsp/libc_stubs.c
  app/main.c
"
SRCS_S="
  bsp/start.S
  $PORT/portASM.S
"

OBJS=()
for f in $SRCS_C; do
  o="build/${OUTBASE}_$(echo "$f" | tr '/.' '__').o"
  XF=""
  [ "$f" = "app/main.c" ] && XF="$XDEF"
  "$GCC" $CFLAGS $XF -c "$f" -o "$o"
  OBJS+=("$o")
done
for f in $SRCS_S; do
  o="build/${OUTBASE}_$(echo "$f" | tr '/.' '__').o"
  "$GCC" $ASFLAGS -c "$f" -o "$o"
  OBJS+=("$o")
done

"$GCC" -march=rv32imac_zicsr_zifencei -mabi=ilp32 -nostdlib -nostartfiles \
  -fno-pic -Wl,--no-relax -Wl,--gc-sections \
  -T bsp/five_sipp_esr.ld "${OBJS[@]}" -lgcc -o "build/${OUTBASE}.elf"

"$OBJCOPY" -O binary "build/${OUTBASE}.elf" "build/${OUTBASE}.bin"
python3 ../sw/bin2hex.py "build/${OUTBASE}.bin" "build/${OUTBASE}.hex"

# size report
echo "---- section sizes ----"
"$SIZE" "build/${OUTBASE}.elf" || true
IMEM_BYTES=$(stat -c%s "build/${OUTBASE}.bin" 2>/dev/null || wc -c < "build/${OUTBASE}.bin")
echo "IMEM image: ${IMEM_BYTES} bytes (limit 32768)"
if [ "$IMEM_BYTES" -gt 32768 ]; then
  echo "ERROR: IMEM image exceeds 32 KB"; exit 1
fi
echo "wrote build/${OUTBASE}.hex"
