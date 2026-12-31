# Branch Prediction

5-SIPP-ESR has a **dynamic branch predictor** in the fetch stage. A correctly
predicted branch or jump costs no bubble; with `BPRED = 0` every taken branch and jump
costs three.

## Components

- **BTB — Branch Target Buffer.** A direct-mapped table of 128 entries (`BTB_BITS`)
  that remembers the targets of previously-taken control-flow instructions, so the target is known
  in the fetch stage. The index is **halfword-granular** (it includes `pc[1]`)
  so compressed (16-bit) instructions do not alias in the BTB.
- **gshare direction predictor.** A table of 512 two-bit saturating counters indexed
  by the fetch PC XOR-ed with the outcomes of the last four branches, predicting
  taken / not-taken for conditional branches (`BHT_BITS`, `GHR_BITS`).
- **RAS — Return Address Stack.** An 8-entry stack pushed on calls
  (`jal`/`jalr` writing `x1`/`x5`) and popped on returns. The BTB marks a return
  as such, and its target comes from the stack. Every return is
  checked in the execute stage.

## Operation

On each fetch, the predictor produces a next-PC. A predicted-taken branch
redirects the front end. A `jal`, a return or a predicted-taken branch that the BTB
does not know redirects from the decode stage (one bubble). When the branch actually resolves in the execute stage:

- a **correct** prediction costs nothing — the pipeline flows;
- a **misprediction** flushes the wrongly-fetched instructions and redirects the
  front end to the correct PC (three bubbles).

The counters, the global history and the BTB are updated when the branch resolves.

Prediction only affects speed: every prediction is checked in the execute stage and
corrected if it was wrong.

## Verification

The predictor is on in all tests: smoke program, co-simulation, random programs
compared with Spike, architecture tests and formal checks (there with smaller tables).
See [Verification](verification.md).
