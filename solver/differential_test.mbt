///|
/// Deterministic xorshift32 PRNG for reproducible differential fuzzing.
priv struct Rng {
  mut state : Int32
}

///|
fn Rng::new(seed : Int32) -> Rng {
  { state: if seed == 0 { 0x1234567 } else { seed }, }
}

///|
fn Rng::next_int(self : Rng, bound : Int32) -> Int32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ ((x >> 17) & 0x7FFF)
  x = x ^ (x << 5)
  self.state = if x == 0 { 1 } else { x }
  let positive = if x < 0 { -(x + 1) } else { x }
  positive % bound
}

///|
fn bf_dfs(
  reg : @solver.OfflineProvider[String, Int32],
  assigned : Map[String, Int32],
  queue : Array[String],
  idx : Int32,
) -> Bool {
  if idx >= queue.length() {
    return true
  }
  let pkg = queue[idx]
  let ver = match assigned.get(pkg) {
    Some(v) => v
    None => return false
  }
  match reg.dependencies_of(pkg, ver) {
    Unavailable(_) => false
    Available(deps) => bf_assign_deps(reg, assigned, deps, 0, queue, idx)
  }
}

///|
fn bf_assign_deps(
  reg : @solver.OfflineProvider[String, Int32],
  assigned : Map[String, Int32],
  deps : Array[(String, @ranges.Range[Int32])],
  d_idx : Int32,
  queue : Array[String],
  q_idx : Int32,
) -> Bool {
  if d_idx >= deps.length() {
    return bf_dfs(reg, assigned, queue, q_idx + 1)
  }
  let (dep_pkg, dep_range) = deps[d_idx]
  match assigned.get(dep_pkg) {
    Some(chosen) =>
      if dep_range.contains(chosen) {
        bf_assign_deps(reg, assigned, deps, d_idx + 1, queue, q_idx)
      } else {
        false
      }
    None => {
      let versions = reg.versions_of(dep_pkg)
      for v in versions {
        if dep_range.contains(v) {
          assigned[dep_pkg] = v
          queue.push(dep_pkg)
          let ok = bf_assign_deps(reg, assigned, deps, d_idx + 1, queue, q_idx)
          ignore(queue.pop())
          assigned.remove(dep_pkg)
          if ok {
            return true
          }
        }
      }
      false
    }
  }
}

///|
/// Independent brute-force backtracking satisfiability oracle that shares ZERO
/// logic with PubGrub (no incompatibilities, no CDCL, no unit propagation).
fn brute_force_satisfiable(
  reg : @solver.OfflineProvider[String, Int32],
  root : String,
  root_ver : Int32,
) -> Bool {
  let assigned : Map[String, Int32] = Map([])
  assigned[root] = root_ver
  bf_dfs(reg, assigned, [root], 0)
}

///|
/// Generate a random range over versions `1..=max_ver`, including singletons,
/// half-open intervals, multi-interval unions, and punctured exclusions.
fn random_range(rng : Rng, max_ver : Int32) -> @ranges.Range[Int32] {
  let kind = rng.next_int(6)
  if kind == 0 {
    @ranges.Range::singleton(1 + rng.next_int(max_ver))
  } else if kind == 1 {
    let lo = 1 + rng.next_int(max_ver)
    let hi = lo + 1 + rng.next_int(max_ver - lo + 1)
    @ranges.Range::between(lo, hi)
  } else if kind == 2 {
    @ranges.Range::higher_than(1 + rng.next_int(max_ver))
  } else if kind == 3 {
    @ranges.Range::lower_than(1 + rng.next_int(max_ver))
  } else if kind == 4 {
    let a = 1 + rng.next_int(max_ver)
    let b = 1 + rng.next_int(max_ver)
    @ranges.Range::singleton(a).union(@ranges.Range::singleton(b))
  } else {
    @ranges.Range::singleton(1 + rng.next_int(max_ver)).complement()
  }
}

///|
/// Build a random multi-package graph (possibly cyclic, with yanked versions
/// and overlapping range constraints).
fn build_random_registry(
  rng : Rng,
  num_pkgs : Int32,
  max_ver : Int32,
  allow_cycles : Bool,
  policy : @solver.SelectionPolicy,
) -> @solver.OfflineProvider[String, Int32] {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new(
    policy~,
  )
  let names : Array[String] = []
  for i = 0; i < num_pkgs; i = i + 1 {
    names.push("p" + i.to_string())
  }
  let root_deps : Array[(String, @ranges.Range[Int32])] = []
  let root_dep_count = 2 + rng.next_int(2)
  for k = 0; k < root_dep_count; k = k + 1 {
    let target = names[rng.next_int(num_pkgs)]
    root_deps.push((target, random_range(rng, max_ver)))
  }
  reg.add_version("root", 1, root_deps)

  for i = 0; i < num_pkgs; i = i + 1 {
    let pkg = names[i]
    for v = 1; v <= max_ver; v = v + 1 {
      if rng.next_int(10) == 0 {
        reg.mark_unavailable(pkg, v, "yanked in fuzz test")
        continue
      }
      let deps : Array[(String, @ranges.Range[Int32])] = []
      let dep_count = rng.next_int(3)
      for k = 0; k < dep_count; k = k + 1 {
        let target_idx = if allow_cycles {
          rng.next_int(num_pkgs)
        } else if i + 1 < num_pkgs {
          i + 1 + rng.next_int(num_pkgs - i - 1)
        } else {
          continue
        }
        if target_idx == i {
          continue
        }
        deps.push((names[target_idx], random_range(rng, max_ver)))
      }
      reg.add_version(pkg, v, deps)
    }
  }
  reg
}

///|
test "differential fuzzing: 120 acyclic graphs match brute-force oracle (Highest)" {
  let rng = Rng::new(20261209)
  let mut sat_count = 0
  let mut unsat_count = 0
  for trial = 0; trial < 120; trial = trial + 1 {
    let num_pkgs = 4 + rng.next_int(3)
    let max_ver = 3 + rng.next_int(2)
    let reg = build_random_registry(rng, num_pkgs, max_ver, false, Highest)
    let oracle_sat = brute_force_satisfiable(reg, "root", 1)
    let provider = reg.to_provider()
    match @solver.resolve(provider, "root", 1) {
      Solved(sol, _) => {
        assert_true(oracle_sat)
        assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
        sat_count += 1
      }
      NoSolution(failure) => {
        assert_false(oracle_sat)
        let report = @solver.format_report(failure)
        assert_true(report.contains("version solving failed"))
        let mermaid = @solver.render_conflict_mermaid(failure)
        assert_true(mermaid.has_prefix("flowchart TD"))
        unsat_count += 1
      }
    }
  }
  assert_true(sat_count > 10)
  assert_true(unsat_count > 10)
}

///|
test "differential fuzzing: 80 cyclic graphs match brute-force oracle (Highest & Lowest)" {
  let rng = Rng::new(987654321)
  let mut sat_count = 0
  let mut unsat_count = 0
  for trial = 0; trial < 80; trial = trial + 1 {
    let policy : @solver.SelectionPolicy = if trial % 2 == 0 {
      Highest
    } else {
      Lowest
    }
    let reg = build_random_registry(rng, 5, 3, true, policy)
    let oracle_sat = brute_force_satisfiable(reg, "root", 1)
    let provider = reg.to_provider()
    match @solver.resolve(provider, "root", 1) {
      Solved(sol, _) => {
        assert_true(oracle_sat)
        assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
        sat_count += 1
      }
      NoSolution(failure) => {
        assert_false(oracle_sat)
        let report = @solver.format_report(failure)
        assert_true(report.contains("version solving failed"))
        unsat_count += 1
      }
    }
  }
  assert_true(sat_count > 5)
  assert_true(unsat_count > 5)
}
