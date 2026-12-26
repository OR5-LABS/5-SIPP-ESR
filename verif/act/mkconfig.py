#!/usr/bin/env python3
"""mkconfig.py <riscv-arch-test checkout> <out dir> <0|1 SECURE> <gcc prefix> <sail_riscv_sim> [esr5|esr3]

Writes the DUT description for the RISC-V Architectural Certification Tests.
It starts from the checkout's own Hazard3 RV32IMACB+U+PMP description (same memory map
and test devices as verif/tb/vtop.cpp) and changes what differs in 5-SIPP-ESR, so this
file is the list of our architectural choices.
"""
import json, os, re, sys, yaml
act, out, secure, gcc, sail = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4], sys.argv[5]
src = f"{act}/config/cores/hazard3/hazard3-rv32imacb-u-pmp"
core = sys.argv[6] if len(sys.argv) > 6 else "esr5"
zicntr = core == "esr3"                             # user-level cycle/instret (no time CSR)
name = f"sipp-{core}" + ("-secure" if secure else "")
os.makedirs(out, exist_ok=True)

# ---- UDB description ---------------------------------------------------------------
d = yaml.safe_load(open(f"{src}/hazard3-rv32imacb-u-pmp.yaml"))
d["name"] = name
d["description"] = {"esr5": "5-SIPP-ESR ", "esr3": "3-SIPP-ESR "}[core] + ("SECURE=1 (M+U, 8 PMP regions)" if secure else "SECURE=0 (M only)")
drop = {"Zbkb", "Zbkx", "Zicntr", "Zihintntl", "Zihintpause"} | (set() if secure else {"U"})
if zicntr: drop -= {"Zicntr"}
ext = [e for e in d["implemented_extensions"] if e["name"] not in drop]
ext += [{"name": "Zicond", "version": "= 1.0.0"}]
d["implemented_extensions"] = ext
p = d["params"]
for k in ("NON_STANDARD_EXTENSION_IMPLEMENTED",): p[k] = False
for k in p:
    if k.startswith("REPORT_"): p[k] = True          # mtval is written for these traps
hpm = [3 <= i <= 6 for i in range(32)]
p.update({
    "MTVAL_WIDTH": 32,
    "REPORT_VA_IN_MTVAL_ON_BREAKPOINT": True,
    "TRAP_ON_UNIMPLEMENTED_CSR": True,
    "MISALIGNED_LDST": True, "MISALIGNED_LDST_EXCEPTION_PRIORITY": "low",
    "MISALIGNED_MAX_ATOMICITY_GRANULE_SIZE": 0, "MISALIGNED_SPLIT_STRATEGY": "custom",
    "MARCHID_IMPLEMENTED": True, "ARCH_ID_VALUE": 0x41535452,
    "MIMPID_IMPLEMENTED": False, "WFI_FINITE": True,
    "HPM_COUNTER_EN": hpm, "HPM_EVENTS": [0, 1, 2, 3, 4, 5, 6],
    "MCOUNTINHIBIT_IMPLEMENTED": False,
    "NUM_PMP_ENTRIES": 16 if secure else 0, "NUM_USABLE_PMP_ENTRIES": 8 if secure else 0,
})
for i in range(3, 7): p[f"HPM_COUNTER{i}_WIDTH"] = 64
for k in ("IMP_ID_VALUE", "COUNTINHIBIT_EN") + (() if zicntr else ("TIME_CSR_IMPLEMENTED",)): p.pop(k, None)
p["MCOUNTENABLE_EN"] = [False] * 32                  # mcounteren reads as zero
if not secure:
    for k in ("MUTABLE_MISA_U", "U_MODE_ENDIANNESS", "UXLEN", "TRAP_ON_ECALL_FROM_U",
              "NUM_USABLE_PMP_ENTRIES", "PMP_GRANULARITY", "PMP_NA4_SUPPORTED", "PMP_NAPOT_SUPPORTED", "PMP_TOR_SUPPORTED"):
        p.pop(k, None)
if core == "esr3":                                   # direct trap vectors only: mtvec.MODE reads 0
    p["MTVEC_MODES"] = [0]; p.pop("MTVEC_BASE_ALIGNMENT_VECTORED", None)
with open(f"{out}/{name}.yaml", "w") as f: yaml.safe_dump(d, f, sort_keys=False)

# ---- Sail reference model ----------------------------------------------------------
j = json.loads(re.sub(r"^\s*//.*$", "", open(f"{src}/sail.json").read(), flags=re.M))
b = j["base"]
b["misa"]["has_non_standard_extensions"] = False
b["mcountinhibit"]["supported"] = False
b["writable_hpm_counters"]["value"] = "0x0000_0078"
b["mcounteren_writable_bits"]["value"] = "0x0"
for k in ("illegal_instruction", "software_breakpoint", "load_access_fault", "samo_access_fault", "fetch_access_fault",
          "load_address_misaligned", "samo_address_misaligned", "fetch_address_misaligned"):
    b["xtval_nonzero"][k] = True
if core == "esr3": b["mtvec"]["vectored"]["supported"] = False
m = j["memory"]
m["pmp"].update({"count": 16 if secure else 0, "usable_count": 8 if secure else 0})
m["misaligned"]["exceptions"]["load_store"] = {"None": None}
m["regions"][1]["attributes"]["misaligned_exceptions"]["load_store"] = {"None": None}
# WFI completes at once when legal. With mstatus.TW=1 it traps in U-mode at once: a zero time
# limit, which the privileged spec allows. "wfi_is_nop" would model a core that never times out.
j["platform"].update({"archid": 0x41535452, "impid": 0, "wfi_is_nop": not secure})
j["platform"]["reservation"].update({"reservation_set_size_exp": 2, "require_exact_reservation_addr": True,
                                     "invalidate_on_same_hart_store": True, "invalidate_on_xret": False})
e = j["extensions"]
for k in ("Zbkb", "Zbkx", "Zicntr", "Zihintntl", "Zihintpause"): e[k]["supported"] = False
e["Zicntr"]["supported"] = zicntr
e["Zicond"]["supported"] = True
e["U"]["supported"] = secure
json.dump(j, open(f"{out}/sail.json", "w"), indent=1)

# ---- macros, linker script, framework file ---------------------------------------
s = open(f"{src}/rvmodel_macros.h").read()
s = re.sub(r"#define RVMODEL_BOOT .*?\n\n", "", s, flags=re.S)                     # nothing to boot
s = re.sub(r"#define RVMODEL_ACCESS_FAULT_ADDRESS_\w+ .*\n", "", s)                 # no bus errors
open(f"{out}/rvmodel_macros.h", "w").write(s)
open(f"{out}/link.ld", "w").write(open(f"{src}/link.ld").read())
open(f"{out}/test_config.yaml", "w").write(f"""name: {name}
compiler_exe: {gcc}gcc
objdump_exe: {gcc}objdump
ref_model_exe: {sail}
udb_config: {name}.yaml
linker_script: link.ld
dut_include_dir: .
""")
print(out, name)
