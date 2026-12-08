# Lab 03: Constraints and coverage

You'll add a covergroup to the Lab 02 testbench and use it to see what the testbench's random
stimulus sends the router and what it never sends. Then you'll constrain the packet to the length
distribution the test plan asks for, and check by counting that the stimulus has it. Last, you'll
write stimulus that reaches the two coverage holes where this lab's two planted bugs are.

Package: [`labs/lab-03-constraints-and-coverage/`](https://github.com/uoftasic/dd105-a/tree/main/labs/lab-03-constraints-and-coverage)

## Before you start

- Finish [Lab 02](lab-02-a-class-testbench-without-uvm-overview.md). This lab's package is the
  Lab 02 testbench with our solution's `monitor.svh` and `scoreboard.svh` in `tb/`. Around them
  it adds a packet that `randomize()` makes, a sink that can stall, an APB read, a tracker that
  predicts each packet's fate, and a check on `DROP_CNT`. Part 1 walks through each of them.
  If your own monitor and scoreboard passed Lab 02's `make check-all`, you can copy them over ours
  (the error counts quoted on this page come from ours, so yours may differ). Run the copy from
  the lab folder, which the last step of this list takes you to:

  ```bash
  cp ../lab-02-a-class-testbench-without-uvm/tb/monitor.svh ../lab-02-a-class-testbench-without-uvm/tb/scoreboard.svh tb/
  ```

- Read [Constrained random on Verilator](../guide/constrained-random-on-verilator.md) and
  [Functional coverage you can read](../guide/functional-coverage-you-can-read.md).
- Keep the [router specification](../reference/router-spec.md) open, and read its
  [Routing](../reference/router-spec.md#routing) section again, because this lab is about the level
  of an output and what the router does with a packet at each level.
- In a terminal on the workbench desktop, load the course and go to the lab folder:

  ```bash
  . /foss/designs/common/.designinit
  mod dd105-a
  cd labs/lab-03-constraints-and-coverage
  ```

Time: about 1 h 30 min. On 2 CPUs, the lab's builds took us 168 s (the first), 100 s (Part 2),
and about 90 s for each of the three rebuilds in Parts 3 and 4, and `make traps` took 9 s.

## Part 1: The testbench you start from

What does the starting testbench check, and does it catch this lab's two bugs?

1. Start the build now, because it takes a while:

   ```bash
   make build
   ```

   It took us 168 s (our other cold builds of this package took 94 to 110 s), and it ends with:

   ```text
   - V e r i l a t i o n   R e p o r t: Verilator 5.054 2026-11-01 rev v5.054
   - Verilator: Built from 48.442 MB sources in 400 modules, into 18.794 MB in 2575 C++ files needing 0.016 MB
   - Verilator: Walltime 167.591 s (elab=1.198, cvt=10.935, bld=154.263); cpu 11.021 s on 2 threads; allocated 685.375 MB
   ========================================================================
    built /w/labs/lab-03-constraints-and-coverage/build/sim in 168 s (43M; the 880M of generated C++ was deleted, SLIM=0 keeps it)
    ccache:  Hits: 95 / 286 (33.22%)  Misses: 191 / 286 (66.78%)
   ========================================================================
    /w/labs/lab-03-constraints-and-coverage/build/sim is up to date.
   ```

   We ran it with the course folder mounted at `/w`; your paths start with
   `/foss/designs/modules/dd105-a` instead. The ccache counts add up over every build in your
   clone, so yours include the builds of Labs 01 and 02. Ours included builds of other labs, so
   the two won't match.

2. While it builds, read the files in `tb/`. Most of them are Lab 02's:

   | File | What it is |
   |---|---|
   | `stream_if.sv`, `apb_if.sv`, `router_tb_top.sv` | Lab 02's interfaces and top module, with the same code |
   | `monitor.svh`, `scoreboard.svh` | Lab 02's monitor and scoreboard: our solution, or yours |
   | `driver.svh` | Lab 02's driver, sink and APB master, with two additions: `apb_master.read()`, and `sink.stall`, which holds `out_ready` at 0 from the next rising edge on, for as long as `stall` is 1 |
   | `packet.svh` | Lab 02's `packet` and `router_cfg`, and a new `rand_packet`, whose DST (`hdr_dst`) and length kind (`kind`) come from `randomize()`. Its constraint `c_dst` keeps a packet on an enabled route. Part 3 adds the weights on `kind` and the constraint that picks the length from `kind`. `router_cfg` still reads `+N`, `+ROUTES` and `+SHOW`, but not Lab 02's `+DSTS` or `+LEN`, because the constraints now choose the DST and the length. |
   | `generator.svh` | randomizes `rand_packet`s, where Lab 02's generator called `$urandom` |
   | `tracker.svh` | new: follows output 0's level and decides each packet's fate |
   | `coverage.svh` | new: the class `router_coverage`, with an empty `sample_pkt()` and no covergroup yet. Part 2 adds the covergroup. |
   | `env.svh` | Lab 02's `env`, with `run()` split into steps a test can call one by one, and a `DROP_CNT` check |
   | `router_test_pkg.sv` | `router_rand_test`, `router_fill_test` and Lab 02's `router_class_test`. `close_holes()` is empty: Part 4 fills it in. |

   The tracker watches the input and output 0 once per cycle, at the falling edge, and handles the
   cycle's input handshake before its output handshake, so the level a header sees counts only
   earlier cycles, as the Routing section defines it. From the routing table and that level it
   decides each packet's fate: NOROUTE, FULL, or forwarded to output 0 or 1. Nothing watches
   output 1, and its sink is always ready, so its level never comes near 8 and the tracker takes it
   as 0. It counts the drops it predicts, and `env.check_drops()` reads `DROP_CNT` over APB and
   reports a `$error` if the two disagree. Lab 02's scoreboard still checks the packets that come
   out of output 0.

   `router_rand_test` sets `CTRL.EN` and runs four phases. Each phase writes a random routing table
   with at least one disabled route and an enabled route to each output, sends 200 random packets
   with both sinks ready, waits for the outputs to drain, checks `DROP_CNT` and then clears it.
   After the last phase it calls `close_holes()` and checks `DROP_CNT` once more.

3. Run the test:

   ```bash
   make run
   ```

   After UVM's release notes you should see:

   ```text
   UVM_INFO @ 0: reporter [RNTST] Running test router_rand_test...
   [PHASE] 1 of 4: routes 011-, 200 packets
   [DROP] DROP_CNT 00000000 as expected
   [PHASE] 2 of 4: routes -01-, 200 packets
   [DROP] DROP_CNT 00000000 as expected
   [PHASE] 3 of 4: routes 10--, 200 packets
   [DROP] DROP_CNT 00000000 as expected
   [PHASE] 4 of 4: routes --01, 200 packets
   [DROP] DROP_CNT 00000000 as expected
   [DROP] DROP_CNT 00000000 as expected
   [ENV] sent 800 packets (3643 beats); output 0 took 1511 beats and output 1 took 2132
   [TRK] 800 packets: 339 to output 0, 461 to output 1, 0 NOROUTE, 0 FULL; the highest level a header saw was 2
   [SB] 800 packets in, 339 predicted for output 0, 339 checked, 0 errors
   DD105: TEST PASSED
   ```

   and last, `ok: 0 UVM_ERROR, 0 UVM_FATAL   0.74 s   log: build/runs/router_rand_test-s1/run.log`.
   The routes are written as Lab 02's `+ROUTES` was: one character per route, `0` or `1` for the
   output, `-` for disabled.

4. This lab's two bugs are B07 and B08. B07 counts a packet for a disabled route as both a
   NOROUTE drop and a FULL drop when the output its route names holds more than 8 beats. B08 drops
   a packet that arrives when its output holds exactly 8 beats, although an output at 8 still has
   room for it. B07 changes no packet that comes out, only `FULL_CNT` (and `STATUS.FULL`), so the
   `DROP_CNT` check is the only check in the package that could see it. Write down whether you
   expect `router_rand_test` to catch the two bugs, then run it against both:

   ```bash
   make check-all
   ```

   You should see:

   ```text
         ok  the golden design                        0 UVM_ERROR, 0 UVM_FATAL        0.7s
   ------------------------------------------------------------------------
     MISSED  tier 2  B07_full_counted_on_disabled_route 0 UVM_ERROR, 0 UVM_FATAL        0.8s
     MISSED  tier 3  B08_admission_off_by_one         0 UVM_ERROR, 0 UVM_FATAL        0.8s
   ------------------------------------------------------------------------
    0 of 2 caught.
    Still hiding from this test:
      B07_full_counted_on_disabled_route
         hides behind: testing each drop reason on its own
      B08_admission_off_by_one
         hides behind: keeping the outputs drained, or flooding them, and never stopping at exactly 8
   ```

   followed by an error line from `make`, because the verdict is a fail. Using the `[TRK]` line
   from step 3, explain why `router_rand_test` can't reach either bug, on any seed.

   <details>
   <summary>Answer</summary>

   Both sinks are always ready, so every beat leaves its output within a couple of cycles of
   arriving, and beats don't pile up. In 800 packets the highest level a header saw was 2. B08
   needs a header that arrives while its output holds exactly 8 beats. B07 needs a NOROUTE drop
   while the output its route names holds more than 8 beats, but `c_dst` keeps every random packet
   on an enabled route, so there are no NOROUTE drops at all (`0 NOROUTE`). The seed changes the
   packets and the routing tables, but not the sinks or `c_dst`.

   </details>

Check: `ok` on the golden design and `0 of 2 caught.`

## Part 2: A covergroup you can read

What does `router_rand_test` send the router, and which fates and levels does it never reach?

1. Read `post_randomize()` in `tb/packet.svh`, and how `kind` is declared. No constraint names
   `kind`. Write down how many of the 800 packets you expect to be 1 beat long, and how many 8.

2. Open `tb/coverage.svh`. The tracker calls `sample_pkt()` once for every packet, with a
   `pkt_fate` record, which is declared in `tracker.svh`. The record holds the packet's length, its
   DST, its fate (`FATE_NOROUTE`, `FATE_FULL`, `FATE_OUT0` or `FATE_OUT1`, which are 0 to 3), and
   the level of the output its route names in the cycle its header was accepted. Write a
   covergroup `cg_pkt` with these coverpoints and bins. Use these names, because the outputs below
   use them:

   | Coverpoint | Bins |
   |---|---|
   | `cp_len` | `len1` to `len8` for 1 to 8 |
   | `cp_dst` | `dst0` to `dst3` |
   | `cp_fate` | `noroute`, `full`, `out0`, `out1` for 0 to 3 |
   | `cp_level` | `empty` for 0, `low` for `[1:7]`, `at_8`, `at_9`, `high` for `[10:16]` |
   | `x_fate_level` | `cross cp_fate, cp_level` |

   Write each bin out by name, as `bins low = {[1:7]};`. Have the values arrive as arguments of
   `sample()`:

   ```systemverilog
   covergroup cg_pkt with function sample(int len, int dst, int fate, int level);
   ```

   with coverpoints on `len`, `dst`, `fate` and `level`. Construct it in `new()`
   (`cg_pkt = new();`), and in `sample_pkt()` pass it the record's fields:

   ```systemverilog
   cg_pkt.sample(f.len, f.dst, int'(f.fate), f.level);
   ```

   This is the form the course uses for every covergroup in a class. The covergroup counts exactly
   the values it was handed, and in Lab 04 a coverage subscriber gets each record in a call and
   passes it on in the same way.

3. Build it:

   ```bash
   make build
   ```

   Adding a covergroup changes what the class holds, so expect a rebuild that costs close to a full
   build; ours took 100 s.

4. Every run writes the hit count of every bin to `coverage.dat` in its run folder, and `make cov`
   merges every `coverage.dat` under `build/runs`, so delete the old runs first and then run the
   test and read its coverage:

   ```bash
   rm -rf build/runs
   make run
   make cov
   ```

   The coverage summary also lists line and other kinds at `0.0% ( 0/ 0)`, because this build
   collects only covergroups. After them you should see:

   ```text
    verilator_coverage: covergroup :  61.0% (19/41)
   ------------------------------------------------------------------------
    41 covergroup bins, 19 hit at least once:
     router_tb_pkg::router_coverage::cg_pkt.cp_dst          4 of 4    bins hit
     router_tb_pkg::router_coverage::cg_pkt.cp_fate         2 of 4    bins hit
     router_tb_pkg::router_coverage::cg_pkt.cp_len          8 of 8    bins hit
     router_tb_pkg::router_coverage::cg_pkt.cp_level        2 of 5    bins hit
     router_tb_pkg::router_coverage::cg_pkt.x_fate_level    3 of 20   bins hit
   ```

   then the 22 empty bins by name: `cp_fate.noroute` and `full`, `cp_level.at_8`, `at_9` and
   `high`, and 17 of the cross's bins. `router_tb_pkg::router_coverage::cg_pkt` is the covergroup
   `cg_pkt` in the class `router_coverage` of the package `router_tb_pkg`, and a cross bin is named
   after its two bins, as in `<out0,at_8>`.

5. `build/coverage/bins.txt` has every bin with its count. Look at `cp_len`:

   ```bash
   grep cp_len build/coverage/bins.txt
   ```

   ```text
          265  router_tb_pkg::router_coverage::cg_pkt.cp_len.len1
           42  router_tb_pkg::router_coverage::cg_pkt.cp_len.len2
           51  router_tb_pkg::router_coverage::cg_pkt.cp_len.len3
           35  router_tb_pkg::router_coverage::cg_pkt.cp_len.len4
           45  router_tb_pkg::router_coverage::cg_pkt.cp_len.len5
           38  router_tb_pkg::router_coverage::cg_pkt.cp_len.len6
           44  router_tb_pkg::router_coverage::cg_pkt.cp_len.len7
          280  router_tb_pkg::router_coverage::cg_pkt.cp_len.len8
   ```

   Compare 265 and 280 with what you wrote down in step 1. Nothing in the packet says how often
   each kind should come out, so where does a third each come from?

   <details>
   <summary>Answer</summary>

   The standard makes an unconstrained `rand` enum uniform over its named values, so each of the
   three kinds should come out about 267 times, and here they came out 265, 255 and 280. The six
   lengths from 2 to 7 share `LEN_MID`'s 255, so each is about 43. A third of the packets are
   single beats and a third are 8 beats long only because the enum has three names. Nobody chose
   that, and the router passed every one of them. The test plan asks for something else, which you
   give the packet in Part 3.

   </details>

6. Read the hides-behind lines that `make check-all` printed in Part 1. Which empty bins would a
   packet hit if it met B08's condition, and which if it met B07's? And of the 41 bins, which can
   no test ever hit, and which can't this testbench hit?

   <details>
   <summary>Answer</summary>

   B08 needs a packet admitted to output 0 at a level of exactly 8, which is `<out0,at_8>`. B07
   needs a NOROUTE drop while the output its route names holds more than 8 beats, which is
   `<noroute,at_9>` or `<noroute,high>`.

   Seven bins are impossible by the specification, because a FULL drop happens only at a level of
   9 or more (`<full,empty>`, `<full,low>`, `<full,at_8>`), and a packet is admitted only at 8 or
   less (`<out0,at_9>`, `<out0,high>`, `<out1,at_9>`, `<out1,high>`). This testbench can't hit two
   more, `<out1,low>` and `<out1,at_8>`, because the tracker takes output 1's level as 0. Three
   more, `cp_fate.full`, `<full,at_9>` and `<full,high>`, need a FULL drop, which the router can
   make but no test in this lab asks for (Part 4 says why). So this testbench can reach 29 of the
   41 bins.

   Bins that this lab can't hit still count in the percentage, which is why you read the list of
   bins rather than the percentage. The `61.0%` follows the standard's formula, which averages the
   coverage of the five items: 100, 100, 50, 40 and 15%. The `(19/41)` beside it counts bins: 19
   of the 41 were hit, which would be 46.3%. Neither number can reach 100% in this lab however good
   your stimulus is.

   </details>

Check: `covergroup :  61.0% (19/41)`, and `len1` at 265.

## Part 3: Weighting and checking the lengths

How do you give the packet lengths the weights that the test plan asks for, and how do you know
the stimulus has them?

1. The test plan asks for a quarter of the packets to be 1 beat long, half to be 2 to 7 beats
   long, and a quarter to be 8 beats long. `rand_packet` in `tb/packet.svh` holds those weights as
   `w_one`, `w_mid` and `w_max`, but no constraint uses them yet. Read `check_lengths()` in
   `tb/env.svh`. It counts the packets that the generator randomized in each of the three groups,
   and compares each count with what the weights ask for. Out of $n$ packets, a group whose share
   of the weight is $p$ should get about $np$ of them, and the count's standard deviation is
   $\sqrt{np(1-p)}$. The check reports an error when a count is more than 4 standard deviations
   from $np$. For the 800 packets of `router_rand_test`, write down the count you expect in each
   group and the range the check accepts.

   <details>
   <summary>Answer</summary>

   1 beat: $800 \times 0.25 = 200$, with a standard deviation of $\sqrt{200 \times 0.75} \approx 12.2$,
   so 200 ± 49. 2 to 7 beats: 400, with $\sqrt{400 \times 0.5} \approx 14.1$, so 400 ± 57.
   8 beats: 200 ± 49, as for 1 beat. A correct class lands outside 4 standard deviations about
   once in 16,000 counts, so a count outside the range means that the weights aren't doing what
   you meant.

   </details>

2. Write the weights first the way the plan reads, as a single `dist` on `len`. In `rand_packet`:

   - make `len` a `rand` field;
   - add `constraint c_len { len dist {1 := w_one, [2:7] := w_mid, 8 := w_max}; }`;
   - in `post_randomize()`, delete the `case` that set `len`, so that only `build(1)` is left.

   Then do the Part 3 TODO in `router_rand_test` in `tb/router_test_pkg.sv`: call
   `e.check_lengths();` after the four phases. Build, and run the test:

   ```bash
   make build
   rm -rf build/runs
   make run
   ```

   The rebuild costs about as much as the last one. You should see the four phases, and then:

   ```text
   [LEN] 800 random packets, weights 25/50/25
   [56715000] %Error: env.svh:164: Assertion failed in router_tb_pkg.env.check_lengths.unnamedblk4: 48 packets of 1 beat, expected 200 +- 49
   [56715000] %Error: env.svh:164: Assertion failed in router_tb_pkg.env.check_lengths.unnamedblk4: 695 packets of 2 to 7 beats, expected 400 +- 57
   [56715000] %Error: env.svh:164: Assertion failed in router_tb_pkg.env.check_lengths.unnamedblk4: 57 packets of 8 beats, expected 200 +- 49
   ```

   and the run ends with `FAIL: 1 UVM_ERROR, 3 assertions`. The scoreboard still checked every
   packet without an error, so the router was fine. The stimulus wasn't what the plan asked for.
   What did the `dist` do with the weight of 50?

   <details>
   <summary>Answer</summary>

   In a `dist`, `:=` gives its weight to every value in a range, so each of the six lengths from
   2 to 7 got a weight of 50. The weights add up to $25 + 6 \times 50 + 25 = 350$, and a single
   beat gets $25/350$ of them, about 57 packets in 800; the lengths 2 to 7 get $300/350$, about
   686. The counts were 48, 695 and 57. The operator `:/` divides its weight across a range
   instead, so `[2:7] :/ w_mid` would give the six lengths 50 between them. Nothing failed to
   solve and the scoreboard saw nothing wrong, so without a count of the lengths this mistake
   would have gone unnoticed.

   </details>

3. Now put the weights on `kind`, and solve `len` from it:

   - delete the `dist` on `len` from `c_len`, and add
     `constraint c_kind { kind dist {LEN_ONE := w_one, LEN_MID := w_mid, LEN_MAX := w_max}; }`.
     Each entry is a single value, so `:=` and `:/` mean the same here. You can write the values
     as the numbers 0 to 2 instead, which the standard treats the same way;
   - in `c_len`, choose `len` from `kind` instead: `(kind == LEN_ONE) -> len == 1;` and so on for
     2 to 7 and for 8.

   Fixing the `:=` would also have worked. The weights on `kind` name the three groups the plan
   talks about, and a test can ask for a group by name, as in `randomize() with { kind == LEN_MAX; }`.

4. Before you rebuild, write down how many of the 800 packets you expect in each `cp_len` bin. Then
   build, run and read the coverage:

   ```bash
   make build
   rm -rf build/runs
   make run
   make cov
   grep cp_len build/coverage/bins.txt
   ```

   The rebuild took 89 s. With the reference solution's `coverage.svh` and `packet.svh` you should
   see

   ```text
   [LEN] 800 random packets, weights 25/50/25
   [LEN]   1 beat       197    expected 200 +- 49
   [LEN]   2 to 7 beats 397    expected 400 +- 57
   [LEN]   8 beats      206    expected 200 +- 49
   ```

   in the run, `ok: 0 UVM_ERROR, 0 UVM_FATAL`, and then:

   ```text
          197  router_tb_pkg::router_coverage::cg_pkt.cp_len.len1
          111  router_tb_pkg::router_coverage::cg_pkt.cp_len.len2
           95  router_tb_pkg::router_coverage::cg_pkt.cp_len.len3
           46  router_tb_pkg::router_coverage::cg_pkt.cp_len.len4
           48  router_tb_pkg::router_coverage::cg_pkt.cp_len.len5
           46  router_tb_pkg::router_coverage::cg_pkt.cp_len.len6
           51  router_tb_pkg::router_coverage::cg_pkt.cp_len.len7
          206  router_tb_pkg::router_coverage::cg_pkt.cp_len.len8
   ```

   Your own constraints may give different counts with the same seed, but `check_lengths()`
   should pass.

5. The six lengths from 2 to 7 share their group's 397 packets, but not evenly: 111 and 95 for 2
   and 3, and 46 to 51 for the rest. Nothing in the class prefers one of the six. Is the
   difference more than chance, and what does it tell you about `len inside {[2:7]}` on this
   simulator?

   <details>
   <summary>Answer</summary>

   Nothing weights the six, so you'd expect about $397/6 \approx 66$ each, with a standard
   deviation of $\sqrt{397 \times \frac{1}{6} \times \frac{5}{6}} \approx 7.4$. 111 is six
   standard deviations above 66, and 46 is nearly three below, so the solver favours 2 and 3.
   Verilator 5.054 spreads values evenly when no `dist` or `solve...before` is involved (Part 2's
   unconstrained `kind` came out even), but here `len` is solved from a `kind` that a `dist`
   chose, and within the range it doesn't choose evenly. The constraint says which lengths are
   allowed; how often each one comes out is the solver's choice, so count it. `check_lengths()`
   checks the three groups because that's what the test plan asks for. If your plan needed the
   six lengths even, you'd count each of them, and on this simulator that check would fail.

   </details>

6. Open `traps/traps.sv`. It has six more small experiments, numbered 1 to 6, each of which
   randomizes a small class 1,000 times (20 times for the arrays in line 5). Experiments 2, 4 and 5
   print two lines each. Experiments 1 to 3 use the
   shape of this lab's packet, and 4 to 6 use shapes that a test might use. Each line prints
   the counts, what the SystemVerilog standard leads you to expect, and `ok` or `OFF` from the same
   4-standard-deviation test as `check_lengths()`. Before you run it, write down what you expect
   each line to show. Then run it. It builds with plain Verilator, without UVM, in seconds:

   ```bash
   make traps
   ```

   You should see:

   ```text
   1  no constraint names kind            LEN_ONE  313  LEN_MID  348  LEN_MAX  339     expected 333 each       ok
   2  kind dist {LEN_ONE := 25, ...}      LEN_ONE  254  LEN_MID  489  LEN_MAX  257     expected 250, 500, 250  ok
   2  len 2 to 7 in those LEN_MID draws    130  120   52   56   72   59                expected 82 each        OFF
   3  the same, with { len == 3; }        failed 0 times, LEN_MID in 1000              expected 0, 1000        ok
   4  solve big before len                big in 527                                   expected 500            ok
   4  the same without solve...before     big in 125                                   expected 125            ok
   5  lens.sum() == 8, dynamic array      failed 20 times in 20                        expected 0              OFF
   5  lens.sum() == 8, fixed array of 8   failed 0 times in 20, sum 8 in 20            expected 0, 20          ok
   6  unique {a}, a is bit [3:0] a[4]     a value repeated in 0                        expected 0              ok
   ```

   Each failed `randomize()` prints UNSATCONSTR warnings, which the target counts instead of
   showing. Compare each line with what you wrote.

   <details>
   <summary>Answer</summary>

   1. The standard makes an unconstrained `rand` enum uniform over its names, about 333 each for
      three names, which is what Part 2 showed.
   2. A `dist` on `kind` gives 250, 500 and 250, written with the enum's names as here or with
      numbers. The second line counts the lengths that `LEN_MID` draws got, and, as in step 5,
      2 and 3 come out more often than the other four, so the line says `OFF`.
   3. With `len == 3`, only `LEN_MID` allows the length, so every call should work and choose
      `LEN_MID`. The `dist` is solved together with the other constraints, so a constraint that
      rules out some of its values doesn't make the call fail.
   4. With `solve big before len`, the standard has the solver choose `big` first, at 50/50, so
      about 500. Without it, each of the 8 solutions is equally likely and `big` is 1 in 8, so
      about 125. An implication says which values go together, not how often each comes out.
   5. Both should work. Verilator can't solve `sum()` on a dynamic array, and fails every call; on
      a fixed-size array it works. This line is a limit of the simulator, not of your constraint,
      and Part 4's `fill_plan` uses a fixed array because of it.
   6. `unique` forbids any two elements from being equal, so no draw should repeat a value.

   </details>

Check: the three `[LEN]` lines with no error, `len1` and `len8` near 200, and the lengths from 2
to 7 adding up to near 400.

## Part 4: Close the two holes

What stimulus reaches B07's and B08's bins, and does the testbench catch the bugs once it does?

1. Work it out on paper first, from the specification's Routing section. Output 0 is empty and its
   sink is stalled. Which packets put it at exactly 8? What happens to the next packet for an
   enabled route to output 0, and then to a packet for a disabled route whose `PORT` is 0?

   <details>
   <summary>Answer</summary>

   Any packets for an enabled route to output 0 whose lengths add up to 8 beats. Nothing leaves
   while the sink is stalled, so the level in the next header's cycle is 8, and a packet for that
   route is admitted (`<out0,at_8>`, B08's bin) and raises the level to between 9 and 16. A packet
   for a disabled route is then a NOROUTE drop at that level (`<noroute,at_9>` or
   `<noroute,high>`, B07's bin), and the specification says it's never counted as FULL as well.

   </details>

2. In `tb/router_test_pkg.sv`, before `router_base_test`, write a class `fill_plan` with
   `rand int unsigned lens[8]`, each 0 to 8, constrained so that `lens.sum()` is 8. A 0 means "no
   packet". The array has a fixed size because of line 5 of the experiments.

3. Fill in `close_holes()`. The test's environment is `e`, and the steps are:

   - `e.write_routes("0---")`: `ROUTE0` enabled to output 0, the other three disabled (with
     `PORT` 0);
   - `e.snk0.stall = 1;` and then `e.cycles(2);`, so the stall reaches the pin before any beat can;
   - randomize a `fill_plan`, and for each length `n` that isn't 0, put
     `rand_packet::make(0, n)` on a queue of `rand_packet`s;
   - one random packet for DST 0: `p = e.gen.new_packet();`, then `p.randomize() with
     { hdr_dst == 0; }`, and onto the queue;
   - one random packet for DST 1, the same way but with `p.c_dst.constraint_mode(0);` before
     `randomize()`, because `c_dst` would otherwise forbid a disabled route and every call would
     fail;
   - `e.send()` with the queue, which returns when the last packet has gone in; then
     `e.snk0.stall = 0;` and `e.drain();`.

   Both tests that call `close_holes()` check `DROP_CNT` after it returns, so `close_holes()`
   doesn't need a check of its own. `randomize() with { len == n; }` would also give a packet of
   `n` beats (line 3 of the experiments), but `make()` builds exactly the packet you ask for
   without the solver, with its beats back to back. A `$display` that prints the plan's lengths
   will help you read the waveform later.

4. The list stops after the packet for DST 1, with output 0 still stalled and holding 9 to 16
   beats. Suppose it sent one more random packet for DST 0 there. What would the golden router do
   with it, and what would this testbench report? Write down your answer before you open ours.

   <details>
   <summary>Answer</summary>

   The router drops it as FULL, because output 0 holds more than 8 beats. The tracker predicts
   that, so the `DROP_CNT` check passes. But Lab 02's scoreboard expects every packet for an
   enabled route with `PORT` 0 to come out of output 0, so it reports the packet missing, even on
   the golden router. We tried it (a 7-beat packet, which cost an 89 s rebuild), and
   `router_fill_test` printed

   ```text
   [DROP] DROP_CNT 00000101 as expected
   [935000] %Error: scoreboard.svh:83: Assertion failed in router_tb_pkg.scoreboard.report.unnamedblk3: out0 never delivered dst 0, 7 beats: 05 97 b0 de 57 f7 62, which went in at 335 ns
   ```

   To check FULL drops, the scoreboard has to model the levels itself, which is what Lab 04's
   scoreboard does. In this lab, don't send a packet for output 0 while output 0 holds more than 8
   beats.

   </details>

5. Build, then run the short test, which calls `close_holes()` on its own and then checks
   `DROP_CNT`:

   ```bash
   make build
   rm -rf build/runs
   make run UVM_TESTNAME=router_fill_test
   ```

   The rebuild took 89 s. Until `close_holes()` sends something, this test fails on the golden
   router, because the scoreboard reports a test that checked no packet. With the reference
   solution you should see:

   ```text
   [HOLES] output 0 stalled and filled to 8 by packets of 4 3 1 beats, then 3 beats for DST 0 and 1 for DST 1
   [DROP] DROP_CNT 00000001 as expected
   [ENV] sent 5 packets (12 beats); output 0 took 11 beats and output 1 took 0
   [TRK] 5 packets: 4 to output 0, 0 to output 1, 1 NOROUTE, 0 FULL; the highest level a header saw was 11
   [SB] 5 packets in, 4 predicted for output 0, 4 checked, 0 errors
   ```

   and `ok: 0 UVM_ERROR, 0 UVM_FATAL`. If the golden router doesn't pass here, read the
   first error in the log. The router is the golden one, so the error points at your stimulus.

6. Run the graded test too, and read the coverage of both runs:

   ```bash
   make run
   make cov
   ```

   With the reference solution you should see `covergroup :  81.0% (26/41)`, with 15 bins never
   hit. Three of the 29 bins this testbench can reach are among them. Which are they, and what
   would hit each one?

   <details>
   <summary>Answer</summary>

   `<noroute,empty>`, `<noroute,low>` and `<noroute,at_8>`. A packet for a disabled route would hit
   them if it arrived while output 0 held 0, 1 to 7 or 8 beats. The only NOROUTE packet in each
   run comes after output 0 has passed 8. In `router_rand_test`'s run the random packet for DST 0
   was 1 beat long, so the packet for DST 1 arrived at a level of 9 and hit `<noroute,at_9>`; in
   `router_fill_test`'s it was 3 beats, and the packet for DST 1 hit `<noroute,high>`.

   </details>

7. Now ask for the verdict:

   ```bash
   make check-all
   ```

   With the reference solution you should see:

   ```text
         ok  the golden design                        0 UVM_ERROR, 0 UVM_FATAL        1.1s
   ------------------------------------------------------------------------
     caught  tier 2  B07_full_counted_on_disabled_route 1 UVM_ERROR, 1 assertion        1.1s
     caught  tier 3  B08_admission_off_by_one         1 UVM_ERROR, 2 assertions       1.1s
   ------------------------------------------------------------------------
    2 of 2 caught.
   ```

   The one `UVM_ERROR` is the test's summary of the testbench's errors, and the assertions are
   the `$error`s themselves, as in Lab 02. `make run BUG=B07` shows the one that fired on B07:

   ```text
   [54125000] %Error: env.svh:130: Assertion failed in router_tb_pkg.env.check_drops: DROP_CNT read 00000101, expected 00000001 (FULL_CNT 0, NOROUTE_CNT 1)
   ```

   `FULL_CNT` is bits 15:8, so the router counted the packet for DST 1 as NOROUTE and as FULL.
   On B08, the same `DROP_CNT` line comes first, and the scoreboard then reports the packet that
   was dropped at level 8 as never delivered.

8. Record the waveforms of `router_fill_test` on both routers and open them:

   ```bash
   make waves UVM_TESTNAME=router_fill_test
   make waves UVM_TESTNAME=router_fill_test BUG=B08
   surfer build/runs/router_fill_test-s1/waves.fst &
   surfer build/runs/router_fill_test-s1-B08/waves.fst &
   ```

   Add `clk` from `router_tb_top` and, from `dut`, `in_valid`, `in_data`, `in_last`, `out0_valid`,
   `out0_ready`, `out0_data` and `level0`, and look at 200 to 460 ns. `level0` is the router's own
   count of the beats in output 0, the value `LEVEL` reads, and Surfer shows it in hex.

   ![router_fill_test on the golden router, 200 to 460 ns, in Surfer](../assets/img/lab-03-fill-golden.png)

   *The golden router. The fill packets `00 7a a9 ad`, `01 f9 0c` and `02` go in with
   `out0_ready` low, and `level0` counts up to 08. The header `03` is accepted at level 8, so its
   packet `03 65 bd` is admitted and `level0` climbs to 0b. The packet `44`, for DST 1, is dropped.
   `out0_ready` rises just after 325 ns, and output 0 delivers all 11 beats.*

   ![The same run with B08 switched on](../assets/img/lab-03-fill-b08.png)

   *B08. The same packets, and `level0` stops at 08, because the packet `03 65 bd` is dropped.
   Output 0 delivers 8 beats.*

   Which rising edge ends the cycle in which the header `03` is accepted, what is `level0` in
   that cycle, and what does `level0` do at that edge on each router?

   <details>
   <summary>Answer</summary>

   The edge at 295 ns. In the cycle that edge ends, `level0` is 08, because the four beats of
   `00 7a a9 ad`, the three of `01 f9 0c` and the one of `02` have gone in, and none has left.
   The specification admits a packet at a level of 8 or less, so the golden router writes `03`
   into output 0 at that edge, and `level0` reads 09 in the next cycle. B08 drops the packet, so
   `level0` stays at 08. Before Part 4 no header arrived at exactly 8, so the two routers did the
   same thing with every packet.

   </details>

Check: `2 of 2 caught.`

## Finishing

You're done when `make check-all` prints `2 of 2 caught.` with your own covergroup in
`tb/coverage.svh`, your constraints in `tb/packet.svh`, and the call to `check_lengths()` and your
`close_holes()` in `tb/router_test_pkg.sv`. The golden run includes the length check, so a
`2 of 2 caught.` also means your lengths passed it.

Questions:

1. The scoreboard and the `DROP_CNT` check you started with passed on both bugs, and you didn't
   change either of them. What did the coverage tell you that the passing test couldn't?

   <details>
   <summary>Answer</summary>

   A pass says that the router agreed with the scoreboard and the tracker on everything the
   stimulus did. The empty bins showed that no header ever arrived while its output held 8 beats
   or more, and that the stimulus never made a NOROUTE or FULL drop. B07 and B08 sat in two of
   those empty bins, so the checks never had a chance to see them, and once the stimulus reached
   them, the same checks caught both.

   </details>

2. Would running the starter on more seeds (`make seeds` runs seeds 1 to 10) have found B08?

   <details>
   <summary>Answer</summary>

   No. Every seed keeps the sinks always ready, so no seed lets output 0 reach 8. More seeds help
   only with holes that random stimulus can reach, and Part 1's answer explains why it can't
   reach these two.

   </details>

3. Your first `c_len` in Part 3 gave the router the wrong mix of lengths, and the scoreboard
   checked every packet without an error. Why couldn't it notice, and what did?

   <details>
   <summary>Answer</summary>

   The scoreboard checks that the router did the right thing with each packet it was sent. Every
   packet was legal, so the router handled each one correctly, and nothing the scoreboard looks
   at was wrong. What was wrong was how often each length was sent, which only a count can show.
   `check_lengths()` counted the lengths and compared each group with what the weights ask for,
   with a tolerance wide enough that a correct class almost never fails it.

   </details>

Submit: nothing for this lab.

## Going further (optional)

- Run `make traps SEED=2` and see which lines move. Then change a class in `traps/traps.sv`,
  predict its line, and run it again.
- Hit the three reachable bins that Part 4 step 6 lists, and check with `make cov`.

Next on the [Course path](../index.md#course-path): the reading on the UVM skeleton, sequences,
monitors and the factory, then Lab 04: The same testbench in UVM.
