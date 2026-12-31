# Verification of 5-SIPP-ESR

Results are quoted together with the RTL hash they belong to (`find rtl -name '*.sv' | sort | xargs
sha256sum | sha256sum`, run inside `rtl/`, first 16 digits). The results are in [tests.md](../tests.md).

| Stage | Entry point | What it checks | Settings |
|---|---|---|---|
| Certification tests | `act/` | The RISC-V Architectural Certification Tests: self-checking programs whose expected values come from the Sail reference model | `SECURE` = 0 and 1 |
| Bounded formal | `formal/` | riscv-formal checks on the RVFI port: no counterexample within the stated number of cycles from reset, for any program and any memory contents | Multiply and divide use riscv-formal's alternative operations; `mseccfg` and the triggers stay at their reset values; small predictor tables; with `SECURE` = 1 an access fault of the checked instruction is left to the PMP proof |
| Equivalence | `formal/equiv.sh` | Two commits of a 3-SIPP core are the same circuit in a given configuration | - |
| PMP proof | `formal/pmp_run.sh` | Unbounded proof (k-induction) that access faults are exactly what the PMP rules demand and that a denied access has no effect | `SECURE` = 1, `mseccfg` = 0, debug port idle |
| Spike lockstep | `lockstep/` | Random programs from riscv-dv's Python generator: PC, encoding, privilege, register write and store of every retired instruction compared with Spike | Synchronous traps |
| Comparison with Spike as a library | `spike/` | Random programs with traps and interrupts; the whole trap state (with `SECURE` = 1 also PMP and Smepmp) is compared with Spike before every instruction, register write and stores after it. With `plant`: one bug at a time, which must be found | `SECURE` = 0 and 1 |
| Lint | `lint.sh` | Verilator `-Wall` with reviewed waivers (`lint.vlt`) | `SECURE` = 0 and 1 |

`tb/` holds the shared testbench: the core with a synchronous 16 MB RAM and test devices, an
ELF loader and an instruction trace.

## Tools

The tools come from their own projects. Versions used:

| Tool | Version |
|---|---|
| riscv-arch-test | `ff048d2af0f435591255c37d2cd07a2f4b2b7c26` |
| Sail RISC-V model | 0.17.1 release binary |
| riscv-formal | `c992aa61fdfe0846c5ed90324c596202a1c69b76` |
| OSS CAD Suite (yosys with slang, sby, boolector) | 2026-12-26 |
| Spike | `7d673bdd2582a39e39d128167c80d0e068124f5d` |
| riscv-dv | `29bc7a389e21bd8b4abdf9ad072b9e51e6a0311f` |
| GCC for the certification tests | xPack riscv-none-elf 15.2.0-1 |

## Running

Build directories must be on a file system that can execute files.

```bash
# testbench, SECURE = 0 or 1
verif/tb/build.sh rtl $W/vt0 0

# certification tests (ACT = riscv-arch-test checkout, with its Python packages in a venv)
python3 verif/act/mkconfig.py $ACT $W/act0 0 <gcc prefix> <sail_riscv_sim>
(cd $ACT && CONFIG_FILES=$W/act0/test_config.yaml WORKDIR=$W/actwork make)
verif/act/run.sh $W/vt0/obj/vtop $W/actwork/sipp-esr5/elfs $W/act0.res

# bounded formal checks, 10 cycles, RV32IMC and bit manipulation
RISCV_FORMAL=... D=10 verif/formal/run.sh rtl $W/f_imc rv32imc 0
RISCV_FORMAL=... D=10 verif/formal/run.sh rtl $W/f_b rv32iZba_Zbb_Zbc_Zbs 0

# lockstep with Spike
RISCV_DV=... DV_PY=... SPIKE=... GCC_PREFIX=... verif/lockstep/run.sh $W/ls $W/vt0/obj/vtop 0

verif/lint.sh
```

## Architectural choices declared to the certification tests

`act/mkconfig.py` is the list: hardware misaligned loads and stores, `mtval` written on every
synchronous trap that defines it, four programmable event counters, machine-level counters,
`mcounteren` = 0 and 8 PMP entries in the SECURE build.
