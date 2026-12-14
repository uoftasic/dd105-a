# Constrained random on Verilator

This page answers: *how do I get the random stimulus I asked for on this simulator, and how do I
know I got it?*

Lab 02's generator chose each packet's DST and length itself, with calls to `$urandom_range`
written into its loop. In [Lab 03](../labs/lab-03-constraints-and-coverage-overview.md) the
generator works on a `rand_packet` instead, a class that adds `rand` fields and constraints to
Lab 02's `packet`. It calls `randomize()`, which hands the constraints to a solver and lets the
solver choose the values. That moves the decisions about what the stimulus looks like out of the
generator's code and into one class, where a test can change them. Constraints say which values
are allowed. How often each allowed value comes out is up to the solver, within the rules the
SystemVerilog standard sets, and an allowed but lopsided spread breaks no constraint and prints
no warning. The only way to know you got the spread you meant is to count it.

This page explains what the standard says `randomize()` does, how to check a distribution by
counting, and what those checks show on Verilator 5.054, the simulator in the course image. The
examples are in
[`guide-examples/constrained-random-on-verilator/`](https://github.com/uoftasic/dd105-a/tree/main/guide-examples/constrained-random-on-verilator).
They're small classes, most of them built on the six operations of SimProc's ALU (Lab 01), and
they build with the course's `uvm.mk` like every lab: in that folder, `make build`, then
`make run UVM_TESTNAME=cr_enum_test` and so on for each test named below. You'll check the router's packet lengths the same way in
[Lab 03, Part 3](../labs/lab-03-constraints-and-coverage-overview.md#part-3-weighting-and-checking-the-lengths).

## rand fields, constraints and randomize()

A class marks the fields it wants chosen with `rand`, and states the rules they must follow in
named `constraint` blocks. Here is an ALU vector:

```systemverilog
typedef enum bit [2:0] {ADD, SUB, OR, NAND, SHL, SHR} alu_op_e;

class alu_vec;
  rand alu_op_e  op;
  rand bit [7:0] A, B;
  constraint c_op    { op inside {[ADD:SHR]}; }
  constraint c_shift { (op inside {SHL, SHR}) -> B < 8'd4; }
endclass
```

SimProc's shifts use only `B[1:0]`, so `c_shift` keeps `B` below 4 whenever the operation is a
shift, and leaves it free otherwise. A call to `v.randomize()` asks for values of `op`, `A` and
`B` that satisfy every constraint block that is switched on, all at once. It returns 1 if it found
such values and 0 if it didn't. A call can add constraints of its own with `with { ... }`, which
apply to that call only, on top of the class's own constraints. A block can be switched off with
`constraint_mode(0)`. The standard also says that every combination of values that satisfies the
constraints is equally likely to be chosen.

`cr_item_test` randomizes one `alu_vec` a few times:

```text
[ITEM] randomize() returned 1: SHR A=cc B=02
[ITEM] randomize() returned 1: OR A=c9 B=24
[ITEM] randomize() returned 1: SUB A=28 B=7b
[ITEM] randomize() returned 1: OR A=42 B=fd
[ITEM] with { op == SUB; A == B; } returned 1: SUB A=09 B=09
[ITEM] with { op == SUB; A == B; } returned 1: SUB A=b6 B=b6
[ITEM] before: SUB A=b6 B=b6
[ITEM] with { op == SHL; B == 5; } returned 0: SUB A=cf B=b6
[ITEM] the same with c_shift off returned 1: SHL A=a1 B=05
```

The call with `{ op == SHL; B == 5; }` can't be satisfied, because `c_shift` says a shift has
`B` below 4. It returned 0, and the run printed an `UNSATCONSTR` warning that quotes the call.
The standard says a failed call leaves the variables as they were, but here `A` changed from `b6`
to `cf`. So after the failed call the object held the old `op` and `B` with a new `A`, which is a
combination that no call asked for. With `c_shift` switched off, the same call succeeds.

That's why every `randomize()` in Labs 01 to 07 and in the guide examples checks what it
returned, and most of them stop the run when it's 0, as in
`` if (!p.randomize()) `uvm_fatal("RAND", ...) ``. It's also why the course's `make run` calls a
run BROKEN when any call failed, even if the test itself passed. This run's verdict was:

```text
 BROKEN: randomize() failed   0.04 s   log: build/runs/cr_item_test-s1/run.log
```

## The solver

Verilator doesn't solve constraints itself. It writes them out in the SMT-LIB language for a
separate solver program, which the environment variable `VERILATOR_SOLVER` names. The course
image has `yices-smt2`. The course's `uvm.mk` sets `VERILATOR_SOLVER` to
`yices-smt2 --incremental` in the environment of every run, and it also builds that command into
the simulator as the default, which the simulator uses when you start it by hand without the
variable. Before it builds or runs anything, `make` checks that the program that
`VERILATOR_SOLVER` names is on your PATH. Asked to use `z3`, which the image doesn't have, it
stops with:

```text
 VERILATOR_SOLVER is "z3 --in", and z3 is not on PATH.
========================================================================
 Without a solver every constrained randomize() returns 0, nothing is
 randomized, and the run still passes. Are you in the course image?
```

As a last check, `dd105_base_test` randomizes a small probe class in its `build_phase` and stops
the run if that fails. Here is the simulator run by hand, without `make`, with `VERILATOR_SOLVER`
naming `z3`:

```text
VlRProcess::open: execvp(z3): No such file or directory
UVM_INFO @ 0: reporter [RNTST] Running test cr_item_test...
%Warning: Subprocess command `z3 --in' failed: exit status 127
%Warning: Unable to communicate with SAT solver, please check its installation or specify a different one in VERILATOR_SOLVER environment variable.
 ... Tried: $ z3 --in
UVM_FATAL labs/common/uvm/dd105_pkg.sv(51) @ 0: reporter [SOLVER] a constrained randomize() failed, so this run cannot randomize anything. Verilator needs VERILATOR_SOLVER="yices-smt2 --incremental" in the environment. Run the test with make, which sets it, or export it before running the simulator by hand.
```

## Checking a distribution

The standard says how often values should come out. For a class with no `dist` and no
`solve...before`, every combination of values that satisfies the constraints is equally likely,
so an unconstrained `rand` enum is uniform over its names and `op inside {[ADD:SHR]}` gives each
of the six operations a sixth. A `dist` gives values weights, and `solve...before` changes the
order in which the solver chooses. Those are the only things that make one legal value more
likely than another.

To check a class, randomize it $n$ times and count each value. A value that the standard gives
probability $p$ should come out about $np$ times. Each draw lands on it or doesn't, so its count
varies from run to run with a standard deviation of $\sqrt{np(1-p)}$. For 1,000 draws of a value
with $p = 1/6$, that is $166.7 \pm 11.8$. The examples here, Lab 03's numbered experiments
(`make traps`, which runs `traps/traps.sv` in that lab) and Lab 03's `check_lengths()` all use
the same rule: a count more than 4 standard deviations from $np$ is
`OFF`, and a line whose counts are all within 4 is `ok`. A correct class lands outside 4 standard
deviations about once in 16,000 counts, so `OFF` means that the class or the simulator isn't
doing what you expected. If a line is close, run more draws or another seed: a real difference
shows up again, and one that came from chance usually doesn't.

`cr_enum_test` randomizes classes whose only constraint, if any, names the enum, 1,000 times each:

```text
[ENUM] 3 names in 2 bits, no constraint:      317  347  336   ok
[ENUM] 4 names in 2 bits, no constraint:      250  248  255  247   ok
[ENUM] 6 names in 3 bits, no constraint:      160  167  179  163  146  185   ok
[ENUM] 8 names in 3 bits, no constraint:      127  116  111  116  131  138  127  134   ok
[ENUM] 4 names, v inside {[N4_A:N4_D]}:       250  250  250  250   ok
[ENUM] 3 names, in a parameterized class:     235  247  262   and 256 values that aren't names   OFF
[ENUM] op inside {[ADD:SHR]}:             ADD  166  SUB  167  OR  167  NAND  167  SHL  166  SHR  167   ok
[ENUM] op dist {[ADD:SHR] := 1}:          ADD  161  SUB  166  OR  163  NAND  173  SHL  176  SHR  161   ok
```

All but one line follow the standard. The lines with `inside` come out closer to even than chance
allows (250 four times, where the standard deviation is 13.7), which the 4-standard-deviation
rule doesn't flag. The spread is right, but counts that close suggest that the draws aren't
independent of each other, which matters only if a test depends on the order in which values
come.

The parameterized class is `class free_param #(type T = e3_t); rand T v;`. Its three-name enum
took the unused code 3 in 256 draws of 1,000, and `randomize()` returned 1 every time with no
warning. No lab writes a class like that. The labs name every `rand` enum in a constraint, as Lab
01's `alu_item` does with `op dist {[ADD:SHR] := 1}`, so that the spread it should have is
written in the class where a reader can check it. The one exception is the `kind` of Lab 03's
starter packet, which you weight yourself in Part 3.

## Weights and other constraints

A `dist` gives each value or range a weight. Under the standard it makes no difference whether you
write the values as enum names or as numbers. For a range, `:=` gives the weight to every value
in the range, and `:/` divides it among them. `cr_dist_test` checks each against the spread the
standard gives:

```text
[DIST] weights 10/20/30/40 by name:    K_ZERO  105  K_ONES  202  K_SAME  288  K_ANY  405   ok
[DIST] weights 10/20/30/40 by number:  K_ZERO  105  K_ONES  214  K_SAME  298  K_ANY  383   ok
[DIST] op dist {[ADD:NAND] := 1, [SHL:SHR] := 1}:   ADD  186  SUB  168  OR  158  NAND  177  SHL  148  SHR  163   ok
[DIST] op dist {[ADD:NAND] :/ 1, [SHL:SHR] :/ 1}:   ADD  151  SUB  122  OR  124  NAND  113  SHL  228  SHR  262   ok
[DIST] op dist {0 := 5, 1 := 1, ...}:   ADD  496  SUB  106  OR   97  NAND  102  SHL  101  SHR   98   ok
```

In the last line, `...` stands for `2 := 1` to `5 := 1`. With `:=`, each of the six operations
has a weight of 1, so each gets a sixth. With `:/`, the
four operations from `ADD` to `NAND` share a weight of 1 and the two shifts share another, so
each shift gets a quarter and each of the other four an eighth. Mixing the two up is an easy
mistake that the solver can't catch, because both are legal. Lab 03, Part 3 has you make it on
the router's packet lengths and catch it with a count.

To the standard, a `dist` is one more constraint, solved together with all the others, including
those that a call adds with `with`. A call fails only if no value satisfies them all:

```text
[DIST] op dist {0 := 5, 1 := 1, ...}, then with { op == SUB; }: randomize() failed 0 times in 1000
[DIST] the same with c_op.constraint_mode(0):              randomize() failed 0 times in 1000
[DIST] op dist {[ADD:SHR] := 1}, then with { op == SUB; }:  randomize() failed 0 times in 1000
```

The weights themselves are promised only "absent any other constraints". When other constraints
rule out some of the values, the standard says only that the result satisfies them; it doesn't
say how the remaining weights are shared out. This class puts the `dist` on a selector, `kind`,
and chooses `A` from `kind`, which is the pattern the labs use:

```systemverilog
typedef enum bit [1:0] {K_ZERO, K_ONES, K_SAME, K_ANY} kind_e;

class vec_kind;
  rand kind_e    kind;
  rand bit [7:0] A, B;
  constraint c_kind { kind dist {0 := 10, 1 := 20, 2 := 30, 3 := 40}; }
  constraint c_A    { (kind == K_ZERO) -> A == 8'h00;
                      (kind == K_ONES) -> A == 8'hFF;
                      (kind == K_SAME) -> A == B; }
endclass
```

```text
[DIST] kind dist, then with { A < 8'h10; }:                   randomize() failed 0 times in 1000
[DIST]   the calls that worked: K_ZERO 190  K_ONES 0  K_SAME 329  K_ANY 481   OFF
[DIST] the same with c_kind.constraint_mode(0):                randomize() failed 0 times in 1000
```

`A < 8'h10` rules out `K_ONES`. Every call worked, and none came out as `K_ONES`, as the
standard requires. The `OFF` compares the other three with their weights shared out over what's
left, 10, 30 and 40 of 80 (125, 375 and 500). That's the spread you'd probably want, but the
standard doesn't promise it, and Verilator 5.054 gave `K_ZERO` more. If a test depends on the
spread under an extra constraint, count it.

The same thing shows inside a kind. Lab 03's packet has `kind dist {LEN_ONE := 25, LEN_MID :=
50, LEN_MAX := 25}` and `(kind == LEN_MID) -> len inside {[2:7]}`. Nothing weights the six
lengths, so the standard would make them equally likely, but on 5.054 lengths 2 and 3 come out
about twice as often as 4 to 7 (line 2 of Lab 03's experiments). Where no `dist` or
`solve...before` was involved, the same simulator spread values evenly in every line of
`cr_enum_test` except the parameterized class.

## solve...before

`solve is_shift before op` asks the solver to choose `is_shift` first, as if it were the only
variable, and then `op`. It changes how often each value comes out without changing which values
are legal. In `cr_solve_test`, `is_shift` chooses between the two shifts and the four other
operations:

```systemverilog
rand bit      is_shift;
rand alu_op_e op;
constraint c { is_shift  -> op inside {SHL, SHR};
               !is_shift -> op inside {ADD, SUB, OR, NAND};
               solve is_shift before op; }
```

The second line below is the same class without `solve...before`, and the third replaces it with
`is_shift dist {0 := 1, 1 := 1}`:

```text
[SOLVE] solve is_shift before op:  is_shift in 487 of 1000 ok;   ADD   79  SUB  125  OR  115  NAND  194  SHL  175  SHR  312   op OFF
[SOLVE] without solve...before:    is_shift in 334 of 1000 ok;   ADD  167  SUB  167  OR  166  NAND  166  SHL  166  SHR  168   op ok
[SOLVE] is_shift dist {0:=1, 1:=1}: is_shift in 502 of 1000 ok;   ADD   56  SUB   53  OR  196  NAND  193  SHL   59  SHR  443   op OFF
```

With `solve...before`, the standard gives `is_shift` half the draws, and then each shift a quarter
and each of the other four an eighth. Without it, each of the six operations is equally likely,
so `is_shift` comes out a third of the time. Asking for `is_shift` half the time with a `dist`
gives the same spread as `solve...before`. Verilator 5.054 got `is_shift` right on all three lines,
but on the two lines that weight it, the operations within each half came out uneven (`SHR` 443
against `SHL` 59). It's the same pattern as Lab 03's lengths: once a `dist` or `solve...before`
weights a selector, the values the selector leaves open aren't spread evenly. Line 4 of Lab 03's
experiments counts only the variable that is solved first, and it comes out as the standard says.

## Arrays: unique and sum()

`unique {a}` forbids any two elements of `a` from being equal, and in line 6 of Lab 03's
experiments no draw of four 4-bit values repeated one. `lens.sum() == 8` works on a fixed-size
array, but on a dynamic array Verilator 5.054 can't solve it, and line 5 of the experiments failed
20 times in 20. That's why the class in Lab 03 that plans a list of packet lengths, `fill_plan`,
has a fixed array `lens[8]`, with a 0 meaning "no packet".

## Seeds

Every run starts the random number generators from a seed, which `make` passes as
`+verilator+seed+N` from its `SEED` variable (1 unless you set it). The same seed gives the same
values. We ran `cr_item_test` twice with seed 1 and got the same nine lines both times, and seed 2
gave a different first line, `SHR A=2d B=02`. So you can rerun a failing test and watch the same
failure happen again, and `make seeds` can run a test on seeds 1 to 10.

A seed reproduces a run only when the testbench is the same, because a different class asks the
solver different questions. That's why Lab 03 says your own constraints may give different counts from
ours with the same seed.

## Counting what came out

A spread that isn't what you meant breaks no constraint and prints no warning, and in a
testbench with a design in it the scoreboard won't notice either, because it checks the design's
answers and not how often each input was sent. The tests on this page count values in arrays of
their own. In Lab 03 you count in two ways. A covergroup counts what the stimulus reached, and
its first run shows about a third of the router's packets 1 beat long and a third 8 beats long
(265 and 280 of 800), because the packet's length comes from a three-name enum, `kind`, that no
constraint weights. Then `check_lengths()` compares the lengths of the random packets with the
test plan's weights, with the 4-standard-deviation rule above, and fails the test when they
don't match. [Functional coverage you can read](functional-coverage-you-can-read.md) explains how
to read the covergroup's counts.

## Check yourself

1. A transaction has `rand bit [1:0] dst;` and `rand mode_e mode;`, where `mode_e` has four
   names, and no constraint mentions `mode`. How many of each name should 1,000 draws give, and
   what range of counts would you accept for each?

   <details>
   <summary>Answer</summary>

   The standard makes an unconstrained enum uniform over its names, so 250 each. The standard
   deviation is $\sqrt{1000 \times 0.25 \times 0.75} \approx 13.7$, so 4 standard deviations
   accept 195 to 305. Count them to check: Verilator 5.054 gave 250, 248, 255 and 247 for such an
   enum above. Then add a constraint that names `mode` anyway, so that the spread you want is
   written in the class.

   </details>

2. A test plan asks for operations in the ratio 2:1:1:1:1:1, `ADD` twice as often as each of the
   others. Someone writes `op dist {ADD := 2, [SUB:SHR] :/ 5}`. Does that give the plan's spread,
   and how would you check?

   <details>
   <summary>Answer</summary>

   `:/ 5` shares a weight of 5 among the five operations from `SUB` to `SHR`, 1 each, so the
   weights are 2, 1, 1, 1, 1, 1, which is what the plan asks for: `ADD` gets $2/7$ and each of the
   others $1/7$. With `:=` instead, each of the five would get 5 and `ADD` only $2/27$. Either
   way, the check is the same: randomize the class, count each operation, and compare each count
   with $np$ and 4 standard deviations, as `cr_dist_test` does.

   </details>

3. A run of your Lab 03 test passes, and the log has one `UNSATCONSTR` warning in it. Why does
   `make run` call it BROKEN rather than ok?

   <details>
   <summary>Answer</summary>

   A failed `randomize()` means that at least one item wasn't what the test asked for. On this
   simulator the failed call can also change some of the item's fields (`A` went from `b6` to
   `cf` above), so the item may hold a mix of old and new values. A pass then says only that the
   router handled whatever was sent, and that isn't the stimulus the test describes.

   </details>

## Further reading

ChipVerify's SystemVerilog pages cover each construct here with longer examples. Their output
comes from commercial simulators. Wherever a spread matters, count it on the simulator you use.

- [SystemVerilog Randomization](https://chipverify.com/systemverilog/systemverilog-randomization)
- [Constraint Blocks](https://chipverify.com/systemverilog/systemverilog-constraint-blocks)
- [Inline Constraints](https://chipverify.com/systemverilog/systemverilog-inline-constraints).
- [Constraints](https://chipverify.com/systemverilog/systemverilog-constraints). One of its
  `dist` examples names a variable `priority`, which is a SystemVerilog keyword, so that example
  doesn't compile.
- [solve before](https://chipverify.com/systemverilog/systemverilog-solve-before) explains
  correctly what the standard means. Verilator 5.054 gave the variable solved first the spread it
  shows in `cr_solve_test`, but not the variable solved after it.
- [Soft Constraints](https://chipverify.com/systemverilog/systemverilog-soft-constraints). It
  says that the solver decides which of two conflicting soft constraints wins. The standard fixes
  the order: a later one beats an earlier one, a derived class beats its base, and an inline
  `with` beats the class.
- [Disable Constraints](https://chipverify.com/systemverilog/systemverilog-disable-constraints),
  for `constraint_mode()`.

Next: [Functional coverage you can read](../guide/functional-coverage-you-can-read.md).
