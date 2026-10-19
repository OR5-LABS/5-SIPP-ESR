#!/usr/bin/env bash
# build_dhrystone.sh — compile Dhrystone 2.1 for 5-SIPP-ESR simulation.
# Usage: ./build_dhrystone.sh [NUMBER_OF_RUNS]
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

RUNS="${1:-500000}"
LDSCRIPT="${LDSCRIPT:-link.ld}"

# C library: use newlib when the toolchain has it; otherwise fall back to
# picolibc (e.g. Ubuntu's gcc-riscv64-unknown-elf + picolibc-riscv64-unknown-elf).
SPECS=""
if ! "$GCC" -print-file-name=libgloss.a | grep -q / && "$GCC" -print-file-name=picolibc.specs | grep -q /; then
  SPECS="--specs=picolibc.specs"
fi

FLAGS="-O2 -march=rv32imc -mabi=ilp32 -nostartfiles -fno-pic -Wl,--no-relax"
INCLUDES="-I."

echo "Compiling Dhrystone for 5-SIPP-ESR (${RUNS} runs)..."

"$GCC" $SPECS $FLAGS $INCLUDES -T "$LDSCRIPT" \
    -DNUMBER_OF_RUNS="${RUNS}" \
    -DCLK_FREQ_HZ=50000000 \
    start.S \
    dhry_1.c \
    dhry_2.c \
    dhry_port.c \
    -o dhrystone.elf

echo "Generating hex..."
"$OBJCOPY" -O binary dhrystone.elf dhrystone.bin
python3 ../../sw/bin2hex.py dhrystone.bin dhrystone.hex
echo "Done. dhrystone.hex is ready."
