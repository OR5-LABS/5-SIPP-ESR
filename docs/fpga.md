# FPGA Bring-up

The `fpga/` directory contains a small bring-up SoC around 5-SIPP-ESR for the Arty A7-100T,
and the benchmark SoC that gave the published results.

## What's included

```
fpga/
├── five_sipp_esr_fpga.sv        bring-up SoC (core + block RAM + UART + CLINT + LEDs)
├── five_sipp_esr_reset_sync.sv  reset synchroniser
├── tb_five_sipp_esr_fpga.sv     simulation testbench (UART banner + LED blink)
├── arty_a7/                    Digilent Arty A7-100T top, build scripts and XDC
└── arty_bench/                 benchmark SoC (CoreMark, Dhrystone), scripts
```

## Simulating the FPGA SoC

Before touching hardware you can run the FPGA SoC in simulation — it boots a
small firmware image that prints a UART banner and blinks an LED:

```bash
./build.sh fpga
```

## Building the bring-up design

`fpga/arty_a7` holds a filelist (`*.f`), build scripts (`*.tcl`), and a constraints file
(`*.xdc`). The program is part of the bitstream, so it is built first. With Vivado and a
RISC-V GCC on your `PATH`:

```bash
mkdir -p fpga/arty_a7/build
./sw/build_fpga_hello.sh
cp sw/firmware.mem fpga/arty_a7/build/
cd fpga/arty_a7
vivado -mode batch -source five_sipp_esr_arty_a7.tcl
```

The design runs at 25 MHz and contains the core, a UART connected to the board's USB-UART
(115200 baud) and four LEDs. The program prints a greeting in a loop.

## Benchmark design

`fpga/arty_bench` has been built with the current core and run on the board at 105 MHz.

## Firmware

The bring-up firmware lives in [`sw/`](https://github.com/OR5-LABS/5-SIPP-ESR/tree/main/sw).
Replace it with your own image to run application code on the board.
