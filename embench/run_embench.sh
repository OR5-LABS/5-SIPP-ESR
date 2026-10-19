#!/usr/bin/env bash
# run_embench.sh — Run Embench IoT benchmark suite on 5-SIPP-ESR simulation.
set -euo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-}"
if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
    GCC="${GCC:-$TC/riscv-none-elf-gcc}"
elif [[ -n "$TC" && -x "$TC/riscv32-unknown-elf-gcc" ]]; then
    GCC="${GCC:-$TC/riscv32-unknown-elf-gcc}"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
    GCC="${GCC:-$TC/riscv64-unknown-elf-gcc}"
elif [[ -n "$TC" && -x "$TC/riscv64-elf-gcc" ]]; then
    GCC="${GCC:-$TC/riscv64-elf-gcc}"
elif command -v riscv-none-elf-gcc &>/dev/null; then
    GCC="${GCC:-riscv-none-elf-gcc}"
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
    GCC="${GCC:-riscv32-unknown-elf-gcc}"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
    GCC="${GCC:-riscv64-unknown-elf-gcc}"
elif command -v riscv64-elf-gcc &>/dev/null; then
    GCC="${GCC:-riscv64-elf-gcc}"
else
    echo "ERROR: RISC-V GCC toolchain not found. Set RISCV_TC or ensure riscv-none-elf-gcc / riscv32-unknown-elf-gcc is in PATH." >&2
    exit 1
fi

if [ ! -d "embench-iot/.git" ]; then
    echo "Cloning Embench IoT repository..."
    rm -rf embench-iot
    git clone https://github.com/embench/embench-iot.git embench-iot
fi

if ! command -v scons &>/dev/null; then
    echo "scons not found. Creating a virtualenv to install it..."
    python3 -m venv venv
    source venv/bin/activate
    pip install scons
else
    # In case we created it earlier
    if [ -f "venv/bin/activate" ]; then
        source venv/bin/activate
    fi
fi

echo "Building tb_five_sipp_esr simulator..."

(cd ../ && ./build.sh)

cd embench-iot

echo "Building benchmarks (scons)..."
# We must use absolute path for config-dir since scons changes directories
CONFIG_DIR=$(realpath ../config/five_sipp_esr)

cflags="-O2 -ffunction-sections -fdata-sections -march=rv32imc_zicsr -mabi=ilp32"
ldflags="-O2 -march=rv32imc_zicsr -mabi=ilp32 -Wl,--gc-sections -static -T${CONFIG_DIR}/link.ld -nostartfiles ${CONFIG_DIR}/start.S"

SCONS_ARGS=()
if [ -f "sconstruct.py" ]; then
    SCONS_ARGS+=("-f" "sconstruct.py")
fi

scons "${SCONS_ARGS[@]}" --config-dir="${CONFIG_DIR}" \
      --build-dir=bd-riscv-speed \
      cc="${GCC}" \
      cflags="${cflags}" \
      ldflags="${ldflags}" \
      user_libs='m' \
      gsf=1

echo "Running benchmarks..."
# PYTHONPATH must include the parent directory to find run_five_sipp_esr.py
OBJCOPY="${GCC%-gcc}-objcopy"
PYTHONPATH=.. ./benchmark_speed.py \
    --builddir bd-riscv-speed \
    --target-module run_five_sipp_esr \
    --cpu-mhz 50 \
    --timeout 300 \
    --objcopy "$OBJCOPY"
