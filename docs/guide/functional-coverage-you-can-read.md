# Functional coverage you can read

This page answers: *how do I find out what my random stimulus actually reached?*

In DD104, functional coverage was a list of questions that you kept yourself (have I run `SUB`
with two different operands? have I taken a backward branch?), and you could answer each of them
with a `for` loop and a set. A **covergroup** is the same kind of list, written in SystemVerilog.
You name the values you care about, the simulator counts how often the stimulus produces each one,
and the counts are written to a file that `verilator_coverage` can merge and report on. In
[Lab 03, Part 2](../labs/lab-03-constraints-and-coverage-overview.md#part-2-a-covergroup-you-can-read)
you write one for the router's packets. `router_rand_test` passes there and catches neither of
the two bugs planted in that lab's router, and your covergroup shows you two holes in the test's
stimulus, which is where those bugs are.

Verilator 5.050 counted each bin right, but it worked out the percentage with a different
formula from the standard's, its `get_coverage()` returned 0, an array of bins on a coverpoint
that's in a cross became a single bin, and `ignore_bins` still counted as bins. Verilator 5.054
does all four as the standard says, but `make cov` still lists an `ignore_bins` set as a bin of
its own. This page shows the form of covergroup in a class that both versions support, where its
counts are written, and how to read them. The example,
[`guide-examples/functional-coverage-you-can-read/`](https://github.com/uoftasic/dd105-a/tree/main/guide-examples/functional-coverage-you-can-read),
samples random ALU vectors.

## Coverpoints, bins and crosses

Here is a covergroup for ALU vectors. It counts the operations, three kinds of value for `A`, and
whether the two operands were equal:

```systemverilog
covergroup cg_alu with function sample(int op, bit [7:0] a, bit eq);
  cp_op: coverpoint op {
    bins add = {0}; bins sub = {1}; bins or_op = {2};
    bins nand_op = {3}; bins shl = {4}; bins shr = {5};
  }
  cp_a: coverpoint a {
    bins zero  = {8'h00};
    bins ones  = {8'hFF};
    bins other = {[8'h01:8'hFE]};
  }
  cp_eq: coverpoint eq {
    bins differ = {0};
    bins equal  = {1};
  }
  x_op_eq: cross cp_op, cp_eq;
endgroup
```

Each **bin** is one question, and its count is the number of samples that answered yes. A
**coverpoint** groups the bins for one value, and a **cross** makes one bin for every combination
of two coverpoints' bins. `x_op_eq` therefore has 6 × 2 = 12 bins, from `add_x_differ` to
`shr_x_equal`. It asks DD104's question about operands for every operation, with a `differ` bin
that counts the vectors with two different operands and an `equal` bin that counts the vectors
with `A == B`.

SimProc programs use equal operands on purpose, because `SUB rX, rX` is how you zero a register
(nearly every program does it) and `NAND rX, rX` is how you write NOT. Equal operands also hide
two of the ALU bugs from Lab 01. With `A == B`, `SUB` gives 0 whichever way round it subtracts
(A01), and a `NAND` that computes NOR (A02) still gives the right answer, because `~(A & A)` and
`~(A | A)` are both `~A`.

The covergroup takes its values as arguments of `sample()`, and whoever calls `sample()` passes
them in. Most examples of a covergroup in a class are written another way, with coverpoints that
read a member of the class, as in `coverpoint v.op`, and a call to `sample()` with no arguments.
Verilator 5.050 doesn't support that form. The example's `CG_MEMBER` build writes `cg_alu` that
way, and Verilator 5.050 printed a warning for it and stopped:

```text
%Warning-COVERIGN: guide-examples/functional-coverage-you-can-read/cov_pkg.sv:48:25: Unsupported: 'covergroup' coverpoint referencing enclosing class member; ignoring covergroup '__vlAnonCG_cg_alu'
%Error: Exiting due to 1 warning(s)
```

Verilator 5.050 ignored the whole covergroup. The course's build stops on any warning that it
hasn't been told to ignore, so this build stopped after 4 s, and you find out from the build
instead of from a coverage report with no bins in it. Verilator 5.054 builds the same file with no
warning, but we haven't checked what its covergroup counts. In Lab 03, Part 2 we have you write the
router's covergroup this way first, so that you see the warning. Lab 04's coverage subscriber,
`router_coverage`, is written in the `with function sample` form, which works on both versions.

## coverage.dat and make cov

By default, the course's `uvm.mk` builds every simulator with Verilator's `--coverage-user`
option, and every run then writes the count of every bin to `coverage.dat` in its own run folder.
`make cov` merges every `coverage.dat` under `build/runs` with `verilator_coverage`. It prints how
many bins of each coverpoint and cross were hit, then lists by name every bin that was never hit,
and it writes every bin with its count to `build/coverage/bins.txt`. Here is what it printed after
one run of `cov_plain_test`, which samples 300 vectors with `A` and `B` uniformly random:

```text
 verilator_coverage: covergroup :  97.2% (43/47)
------------------------------------------------------------------------
 48 covergroup bins, 43 hit at least once:
  cov_pkg::alu_cov::cg_alu.cp_a                   3 of 3    bins hit
  cov_pkg::alu_cov::cg_alu.cp_eq                  2 of 2    bins hit
  cov_pkg::alu_cov::cg_alu.cp_op                  6 of 6    bins hit
  cov_pkg::alu_cov::cg_alu.x_op_eq                8 of 12   bins hit
  cov_pkg::alu_cov::cg_arr.cp_alone               4 of 4    bins hit
  cov_pkg::alu_cov::cg_arr.cp_crossed             4 of 4    bins hit
  cov_pkg::alu_cov::cg_arr.cp_half                2 of 2    bins hit
  cov_pkg::alu_cov::cg_arr.x_w_half               8 of 8    bins hit
  cov_pkg::alu_cov::cg_ign.cp_op                  6 of 7    bins hit
------------------------------------------------------------------------
 5 bins never hit:
    cov_pkg::alu_cov::cg_alu.x_op_eq.<add,equal>
    cov_pkg::alu_cov::cg_alu.x_op_eq.<or_op,equal>
    cov_pkg::alu_cov::cg_alu.x_op_eq.<shl,equal>
    cov_pkg::alu_cov::cg_alu.x_op_eq.<shr,equal>
    cov_pkg::alu_cov::cg_ign.cp_op.unused
```

Above the `covergroup` line, the summary also lists line, toggle and four other kinds of
coverage, all at `0.0% ( 0/ 0)`, because the course's builds collect only covergroups.
`cov_pkg::alu_cov::cg_alu` is the covergroup `cg_alu` in the class `alu_cov` of the package
`cov_pkg`, and a cross bin is named after its two bins, as in `<add,equal>`.

The other two covergroups in the list, `cg_arr` and `cg_ign`, are in the example to show how
Verilator counts bins, and the next section comes back to them. In `cg_alu`, every operation and
every kind of `A` came up, but no `ADD`, `OR`, `SHL` or `SHR` vector had equal operands, so four
of the twelve cross bins are empty. Only 2 of the 300 vectors had `A == B`, which is about what
uniform random operands give, because `B` matches `A` in one vector in 256. `cov_biased_test`
makes `A == B` in one vector in eight, and that fills the cross:

![The cross x_op_eq as a grid of counts after cov_plain_test, with four empty bins in the equal row, and after cov_biased_test, with all twelve hit.](../assets/img/functional-coverage-cross.svg)

*The 12 bins of `x_op_eq` after one run of each test. With uniform operands, the `equal` row has a
count of 1 for `sub` and `nand_op` and 0 for the other four operations. With `A == B` in one
vector in eight, every bin is hit.*

## The percentage

The standard gives a covergroup the average of the coverage of its coverpoints and crosses, and
doesn't simply divide the bins hit by the bins. For `cg_alu` on its own, the test's report phase
prints what the covergroup's two methods return:

```text
[COV] cg_alu: get_inst_coverage() = 91.67, get_coverage() = 91.67
```

That is the standard's formula: `cp_op`, `cp_a` and `cp_eq` (100% each) averaged with `x_op_eq`
(8 of 12, 66.67%). Counting bins instead would give 19 hit out of `cg_alu`'s 23, 82.61%, which is
what Verilator 5.050's `get_inst_coverage()` returned, and its `get_coverage()`, which the standard
defines as the coverage of the covergroup type as a whole, returned 0. The test printed 100.00 for
`cg_arr` and for `cg_ign`, and `make cov`'s `97.2%` is the average of the three covergroups
(91.67, 100 and 100). The `(43/47)` beside it counts bins hit and bins, one fewer bin than
`make cov`'s list of 48. Verilator 5.050 printed `82.9% (34/41)` on that line, and its percentage
was just the bins hit over the bins, every bin of every covergroup counted the same, crosses
included.

The example's other two covergroups show two more places where Verilator 5.050 differed from the
standard, and these change the bins themselves:

```systemverilog
covergroup cg_arr with function sample(int v, int w);
  cp_alone:   coverpoint v { bins v[] = {[0:3]}; }
  cp_crossed: coverpoint w { bins w[] = {[0:3]}; }
  cp_half:    coverpoint v { bins lo = {[0:1]}; bins hi = {[2:3]}; }
  x_w_half:   cross cp_crossed, cp_half;
endgroup

covergroup cg_ign with function sample(int op);
  cp_op: coverpoint op { bins op[] = {[0:7]}; ignore_bins unused = {6, 7}; }
endgroup
```

- An array of bins on a crossed coverpoint. `bins v[] = {[0:3]}` gives four bins on `cp_alone`
  and four on `cp_crossed`, and the cross `x_w_half` has the standard's 8, all of them hit
  above. On Verilator 5.050 the array on `cp_crossed` became a single bin, `w`, which counted all
  300 samples, and the cross had 2 bins. Lab 03 asks you to write every bin of a crossed
  coverpoint out by name, which gives the same bins on both versions.
- `ignore_bins`. The standard removes 6 and 7 from `cp_op`, which leaves 6 bins, all of them hit,
  so `cp_op` is at 100%, and that's what `get_inst_coverage()` printed. `make cov` still lists the
  ignored set as a bin of its own, `unused`, which no sample hits, so it shows 6 hit of 7.
  Verilator 5.050 also kept `op[6]` and `op[7]` as bins, counted 6 hit of 9, and its
  `get_inst_coverage()` gave a third answer, 75.00.

In Lab 03, Part 2 you work the same sums for the router's covergroup. On Verilator 5.050 they
came to 46.3% by Verilator's formula and 61% by the standard's. Twelve of that covergroup's 41
bins can't be hit by any test in the lab, and they count in both percentages, so neither can
reach 100% however good your stimulus is. The counts in `coverage.dat` don't depend on either
formula, so to find the holes, read the list of bins that were never hit at the end of
`make cov`'s output, as you did above for the four `equal` bins.

## Three kinds of empty bin

A bin can be empty for one of three reasons. Some bins can't be hit by any test, because the
specification rules them out. Bins for the values 6 and 7 of `cg_ign`'s `cp_op` would be two of
them, since SimProc's ALU has only the six operations 0 to 5, and that's why the example puts
those values in `ignore_bins`. The router's `full_x_low` in Lab 03 is another, since the router
drops a packet as FULL only when the output its route names holds more than 8 beats. Some bins can
be hit, but not by the testbench you have, because of how it was built. Lab 03's tracker takes
output 1's level as 0, for example, so `out1_x_low` stays empty until you fix that in Lab 04. The
rest are holes in the stimulus, like the `equal` bins above, and those are the ones worth your time,
because a bug can sit in them. Lab 03, Part 2 asks you to sort the router's 41 bins into these
three groups, and both of the lab's planted bugs are in bins of the third.

## Check yourself

1. A coverpoint `cp_kind` has `bins k[] = {[0:3]}` and is crossed with a coverpoint that has two
   bins. How many bins does the cross have on Verilator 5.054, and how many did it have on 5.050?

   <details>
   <summary>Answer</summary>

   Eight on 5.054, 4 × 2 as the standard says. Two on 5.050, because `k[]` became a single bin on
   a crossed coverpoint. Written out by name (`bins k0 = {0}; bins k1 = {1};` and so on), the four
   bins give a cross of 8 on both.

   </details>

2. A run's report prints `get_coverage() = 0.00` for its covergroup. Was nothing covered?

   <details>
   <summary>Answer</summary>

   On Verilator 5.050 you can't tell. In the example's `cov_biased_test` run, all 23 of `cg_alu`'s
   bins were hit, and 5.050's `get_coverage()` still returned 0. On 5.054 the same run printed
   100.00. Either way, read the counts from `make cov`.

   </details>

3. After `cov_plain_test`, `make cov` reports `97.2% (43/47)` and lists 5 bins never hit. Which
   of them would more seeds of the same test fill, and which can no test fill?

   <details>
   <summary>Answer</summary>

   More seeds would fill the four `equal` bins, but slowly, because only about one vector in 256
   has equal operands and those few are spread over six operations. `unused` is the ignored set,
   the values 6 and 7, which SimProc's ALU doesn't have, so no sample is meant to hit it.

   </details>

## Further reading

ChipVerify's coverage pages explain the language well, but the numbers on them come from
commercial simulators.

- [Covergroup and Coverpoint](https://chipverify.com/systemverilog/systemverilog-covergroup-coverpoint).
  Correction: it says a 32-bit coverpoint with default bins would make billions of bins; the
  standard caps automatic bins at `auto_bin_max`, 64 by default, so it makes 64 range bins.
- [Coverpoint Bins](https://chipverify.com/systemverilog/systemverilog-coverpoint-bins), for
  `bins x[]`, `bins x[N]` and `default`. It doesn't cover `ignore_bins` or `illegal_bins` on a
  coverpoint, or transition bins.
- [Cross Coverage](https://chipverify.com/systemverilog/systemverilog-cross-coverage), for
  `binsof` and `intersect`. Verilator 5.050 computed the percentage differently (bins hit over
  all bins) and made an array of bins on a crossed coverpoint one bin. Verilator 5.054 does both
  as the standard says.
- [Functional Coverage](https://chipverify.com/systemverilog/systemverilog-functional-coverage).
  Correction: its `sample()` example constructs the covergroup with `CovGrp = new;`, which assigns
  to the type name; it needs an instance variable. It also repeats the claim that default bins
  make "one bin per value".
- [UVM Functional Coverage](https://www.chipverify.com/uvm/uvm-functional-coverage), for a
  coverage subscriber. Its covergroup reads a member of the class, which Verilator 5.050 ignores
  (the COVERIGN warning above). Verilator 5.054 builds it, but we haven't checked its counts, so
  write yours `with function sample`, as Lab 04's `router_coverage` is written.

Next: [Lab 03: Constraints and coverage](../labs/lab-03-constraints-and-coverage-overview.md).
