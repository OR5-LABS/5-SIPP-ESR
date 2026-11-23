#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

# Standard toolchain paths
if [[ -d "/opt/riscv/bin" && ":$PATH:" != *":/opt/riscv/bin:"* ]]; then
  export PATH="/opt/riscv/bin:$PATH"
fi

TC="${RISCV_TC:-}"
if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv-none-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
elif [[ -n "$TC" && -x "$TC/riscv32-unknown-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv32-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv32-unknown-elf-objcopy}"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv64-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv64-unknown-elf-objcopy}"
elif [[ -n "$TC" && -x "$TC/riscv64-elf-gcc" ]]; then
  GCC="${GCC:-$TC/riscv64-elf-gcc}"
  OBJCOPY="${OBJCOPY:-$TC/riscv64-elf-objcopy}"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv-none-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv-none-elf-objcopy}"
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv32-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv32-unknown-elf-objcopy}"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv64-unknown-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv64-unknown-elf-objcopy}"
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC="${GCC:-riscv64-elf-gcc}"
  OBJCOPY="${OBJCOPY:-riscv64-elf-objcopy}"
else
  echo "ERROR: RISC-V GCC toolchain not found. Set RISCV_TC or ensure riscv-none-elf-gcc / riscv32-unknown-elf-gcc is in PATH." >&2
  exit 1
fi

# C library: use newlib when the toolchain has it; otherwise fall back to
# picolibc (e.g. Ubuntu's gcc-riscv64-unknown-elf + picolibc-riscv64-unknown-elf).
SPECS=""
if ! "$GCC" -print-file-name=libgloss.a | grep -q / && "$GCC" -print-file-name=picolibc.specs | grep -q /; then
  SPECS="--specs=picolibc.specs"
fi

FLAGS="-O2 -march=rv32imc -mabi=ilp32 -nostartfiles -nostdlib -fno-builtin-memset -fno-builtin-memcpy -fno-pic -Wl,--no-relax"
INCLUDES="-I. -Ibarebones"

echo "Compiling CoreMark for 5-SIPP-ESR..."

ITERATIONS="${1:-1}"

LDSCRIPT="${LDSCRIPT:-link.ld}"

"$GCC" $FLAGS $INCLUDES -T "$LDSCRIPT" \
    -DITERATIONS=$ITERATIONS -DFLAGS_STR="\"$FLAGS\"" \
    start.S \
    core_portme.c \
    core_list_join.c \
    core_main.c \
    core_matrix.c \
    core_state.c \
    core_util.c \
    barebones/ee_printf.c \
    -lgcc \
    -o coremark.elf

echo "Generating hex file..."
"$OBJCOPY" -O binary coremark.elf coremark.bin
python3 ../../sw/bin2hex.py coremark.bin coremark.hex
echo "Done. coremark.hex is ready."
