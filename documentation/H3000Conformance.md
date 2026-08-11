# H3000 conformance branch

This branch keeps the upstream core intact on `master` and carries the
single-clock `mc6809is` integration work separately.  The H3000 needs the bus
ordering of a non-E MC68A09, including quarter-cycle E/Q timing and valid-memory
access qualification.

The branch selects the Standard BSD license in `documentation/LICENSE.md` for
the inherited Greg Miller core.  The original copyright and the Sorgelig and
RndMnkIII revision credits remain in `mc6809is.v`.

The focused tests in `tests/h3000` cover five integration hazards:

- SWI3 must select the vector at `FFF2`, not the SWI vector at `FFFA`.
- NMI remains inhibited until an instruction actually writes S.  Internal
  stack increments/decrements do not arm NMI, while `LDS #0` does.
- reset drives the interrupt, HALT, and DMA synchronizer state inactive and
  known before execution resumes.
- predictive AVMA advances into every valid byte write in a full interrupt
  stack frame, including the final CC byte.  The testbench registers AVMA at
  accepted fall-E boundaries so writes and vector reads are qualified by the
  current cycle's VMA, not by the raw next-cycle prediction.
- `DReadIndependent` is asserted for the CLR read/modify/write read phase, but
  not for INC or TST at the same address.  This lets an integration wrapper
  decide whether current read data is causally required without address-based
  heuristics.

The SWI3 defect is reported in upstream
[issue 5](https://github.com/cavnex/mc6809/issues/5), the reset contribution is
upstream [pull request 4](https://github.com/cavnex/mc6809/pull/4), and the
final-CC AVMA defect is upstream
[pull request 7](https://github.com/cavnex/mc6809/pull/7).  The NMI regression
also locks the Motorola requirement that NMI remain inhibited until S is
initialized rather than merely until internal stack motion changes its value.

These are regression gates, not a complete MC6809 compliance suite.  In
particular, the H3000 BRAIN SYNC/MRDY quarter-phase scheduler belongs in the
board integration wrapper; it is deliberately not approximated inside this
CPU core.  `AVMA` itself remains the core's advance/predictive signal: a board
wrapper must reset-seed a current-cycle VMA register to valid and update it
from AVMA only when fall-E is accepted.

Run all tests and the open-source implementation checks with:

```sh
make -C tests/h3000 test
make -C tests/h3000 lint
make -C tests/h3000 synth
```

The ECP5 synthesis gate disables ABC9's CE-to-SRST rewrite, then requires zero
post-synthesis strongly connected components and a clean structural check.
This preserves the core's clock-enable flops while making combinational-loop
regressions a hard failure.

The simulator build is placed under `/tmp` by default.  Set `BUILD` to use a
different disposable output directory.
