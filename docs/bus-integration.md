# Bus Integration

5-SIPP-ESR has a simple native memory interface. The repository also holds an
**AXI4-Lite** master bridge as a standalone module with its own test bench.

## Native interface

The core drives an instruction-fetch port and a load/store port with byte strobes,
both for memories with synchronous read: the address comes one clock before the data.
The latency is fixed at one clock. `imem_rdata` must hold while `imem_en` is 0. The reference SoC (`five_sipp_esr_soc.sv`) wires
these directly to on-chip memories and peripherals.

## AXI4-Lite bridge (standalone module)

`rtl/five_sipp_esr_axi_lite.sv` is an **AXI4-Lite master** that adapts a
request/response interface (`req_valid`/`req_ready`, `rsp_valid`) to the five AXI channels (AW / W / B / AR / R) with
`VALID`/`READY` handshakes and byte strobes (`WSTRB`). It carries one
outstanding transaction and returns the AXI response to the
requester.

### Verification

`build.sh axi` exercises the bridge against a WSTRB-aware slave-memory BFM that
injects wait states on every channel, checking:

- word and sub-word (byte / half, via `WSTRB`) read/write integrity;
- untouched-cell preservation;
- an `OKAY` response on every transaction.

The testbench `tb/tb_five_sipp_esr_axi.sv` runs under Icarus Verilog.

Expected output:

```
AXI: PASS
```
