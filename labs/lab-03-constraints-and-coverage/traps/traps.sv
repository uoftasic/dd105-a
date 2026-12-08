// DD105-A Lab 03: constraint experiments.
//
//   make traps            build this file and run it (seconds: no UVM, no router)
//   make traps SEED=2     the same with another seed
//
// Each experiment randomizes a small class 1000 times (20 for the arrays in
// line 5), counts what came out, and prints the counts beside what the
// SystemVerilog standard leads you to expect. The last word on each line is
// the verdict: ok if every count is within 4 standard deviations of its
// expected value, OFF if one isn't. Before you run it, write down what you
// expect each line to show. Lines 1 to 3 use the shape of the lab's packet;
// lines 4 to 6 use shapes that a test can use. Change them and run again; the
// build takes a few seconds.

package traps_pkg;
  // The packet's length kinds, as in tb/packet.svh: three names in two bits.
  typedef enum bit [1:0] {LEN_ONE, LEN_MID, LEN_MAX} len_kind_e;

  // 1. A rand enum that no constraint names, as kind is in tb/packet.svh.
  class t1_free;
    rand bit [1:0]  dst;
    rand len_kind_e kind;
  endclass

  // 2 and 3. The weights on a selector, kind, and len solved from kind, as
  //    in the solution's rand_packet.
  class t2_sel;
    rand len_kind_e   kind;
    rand int unsigned len;
    constraint c_kind { kind dist {LEN_ONE := 25, LEN_MID := 50, LEN_MAX := 25}; }
    constraint c_len  { (kind == LEN_ONE) -> len == 1;
                        (kind == LEN_MID) -> len inside {[2:7]};
                        (kind == LEN_MAX) -> len == 8; }
  endclass

  // 4. solve...before: make half the packets 8 beats long.
  class t4_solve;
    rand bit          big;
    rand int unsigned len;
    constraint c { big -> len == 8; !big -> len inside {[1:7]}; solve big before len; }
  endclass

  class t4_plain;
    rand bit          big;
    rand int unsigned len;
    constraint c { big -> len == 8; !big -> len inside {[1:7]}; }
  endclass

  // 5. Packet lengths that add up to 8, in a dynamic array and in a fixed one
  //    (where a 0 means "no packet").
  class t5_dynamic;
    rand int unsigned lens[];
    constraint c { lens.size() inside {[1:8]};
                   foreach (lens[i]) lens[i] inside {[1:8]};
                   lens.sum() == 8; }
  endclass

  class t5_fixed;
    rand int unsigned lens[8];
    constraint c { foreach (lens[i]) lens[i] inside {[0:8]};
                   lens.sum() == 8; }
  endclass

  // 6. unique on an array.
  class t6_array;
    rand bit [3:0] a[4];
    constraint c { unique {a}; }
  endclass

  // ok if every count got[i] is within 4 standard deviations of n * p[i],
  // where a count of n draws that each land in a bin with probability p has
  // a standard deviation of sqrt(n * p * (1 - p)); OFF otherwise.
  function automatic string verdict(int unsigned got[$], real p[$], int unsigned n);
    real want, tol, diff;
    foreach (got[i]) begin
      want = n * p[i];
      tol  = 4.0 * $sqrt(want * (1.0 - p[i]));
      diff = real'(got[i]) - want;
      if (diff > tol || diff < -tol) return "OFF";
    end
    return "ok";
  endfunction
endpackage

module traps;
  import traps_pkg::*;

  localparam int unsigned N = 1000;

  t1_free    e1  = new();
  t2_sel     e2  = new();
  t2_sel     e3  = new();
  t4_solve   e4a = new();
  t4_plain   e4b = new();
  t5_dynamic e5a = new();
  t5_fixed   e5b = new();
  t6_array   e6  = new();

  int unsigned h1[3], h2[3], hl[9], h3[3], f3, n4a, n4b, f5a, f5b, ok5b, d6, sum, mid;
  int          ok;

  function automatic string pad(string s, int n);
    while (s.len() < n) s = {s, " "};
    return s;
  endfunction

  // One line: the experiment, what came out, what the standard leads you to
  // expect, and the verdict.
  function automatic void show(string what, string got, string want, string v);
    $display("%s%s%s%s", pad(what, 39), pad(got, 45), pad({"expected ", want}, 24), v);
  endfunction

  function automatic string kinds(int unsigned h[3]);
    return $sformatf("LEN_ONE %4d  LEN_MID %4d  LEN_MAX %4d", h[0], h[1], h[2]);
  endfunction

  initial begin
    repeat (N) begin
      if (e1.randomize() != 0) h1[e1.kind]++;
      if (e2.randomize() != 0) begin h2[e2.kind]++; hl[e2.len]++; end
      ok = e3.randomize() with { len == 3; };
      if (ok == 0) f3++; else h3[e3.kind]++;
      if (e4a.randomize() != 0 && e4a.big) n4a++;
      if (e4b.randomize() != 0 && e4b.big) n4b++;
      if (e6.randomize() != 0 && (e6.a[0] == e6.a[1] || e6.a[0] == e6.a[2] || e6.a[0] == e6.a[3] ||
                                  e6.a[1] == e6.a[2] || e6.a[1] == e6.a[3] || e6.a[2] == e6.a[3])) d6++;
    end
    repeat (20) begin
      if (e5a.randomize() == 0) f5a++;
      if (e5b.randomize() == 0) f5b++;
      else begin
        sum = 0;
        foreach (e5b.lens[i]) sum += e5b.lens[i];
        if (sum == 8) ok5b++;
      end
    end
    for (int l = 2; l <= 7; l++) mid += hl[l];

    show("1  no constraint names kind", kinds(h1), "333 each",
         verdict('{h1[0], h1[1], h1[2]}, '{1.0/3, 1.0/3, 1.0/3}, N));
    show("2  kind dist {LEN_ONE := 25, ...}", kinds(h2), "250, 500, 250",
         verdict('{h2[0], h2[1], h2[2]}, '{0.25, 0.5, 0.25}, N));
    show("2  len 2 to 7 in those LEN_MID draws",
         $sformatf("%4d %4d %4d %4d %4d %4d", hl[2], hl[3], hl[4], hl[5], hl[6], hl[7]),
         $sformatf("%0d each", (mid + 3) / 6),
         verdict('{hl[2], hl[3], hl[4], hl[5], hl[6], hl[7]},
                 '{1.0/6, 1.0/6, 1.0/6, 1.0/6, 1.0/6, 1.0/6}, mid));
    show("3  the same, with { len == 3; }",
         $sformatf("failed %0d times, LEN_MID in %0d", f3, h3[1]), "0, 1000",
         verdict('{f3, h3[0], h3[1], h3[2]}, '{0.0, 0.0, 1.0, 0.0}, N));
    show("4  solve big before len", $sformatf("big in %0d", n4a), "500",
         verdict('{n4a}, '{0.5}, N));
    show("4  the same without solve...before", $sformatf("big in %0d", n4b), "125",
         verdict('{n4b}, '{0.125}, N));
    show("5  lens.sum() == 8, dynamic array", $sformatf("failed %0d times in 20", f5a), "0",
         f5a == 0 ? "ok" : "OFF");
    show("5  lens.sum() == 8, fixed array of 8",
         $sformatf("failed %0d times in 20, sum 8 in %0d", f5b, ok5b), "0, 20",
         f5b == 0 && ok5b == 20 ? "ok" : "OFF");
    show("6  unique {a}, a is bit [3:0] a[4]", $sformatf("a value repeated in %0d", d6), "0",
         d6 == 0 ? "ok" : "OFF");
    $finish;
  end
endmodule
