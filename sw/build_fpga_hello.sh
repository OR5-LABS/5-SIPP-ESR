#!/usr/bin/env bash
# build_fpga_hello.sh — assemble the FPGA bring-up demo into firmware.mem
# ($readmemh, one 32-bit word per line) for five_sipp_esr_fpga.
set -euo pipefail
cd "$(dirname "$0")"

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

OUT="${1:-firmware.mem}"

"$GCC" -march=rv32imc -mabi=ilp32 -nostdlib -nostartfiles -fno-pic \
       -Wl,--no-relax -T fpga_hello.ld fpga_hello.S -o fpga_hello.elf
"$OBJCOPY" -O binary fpga_hello.elf fpga_hello.bin
python3 bin2hex.py fpga_hello.bin "$OUT"
echo "wrote $OUT"
