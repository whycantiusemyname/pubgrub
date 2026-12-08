///|
/// Operational counters recorded during a single PubGrub solve run.
#derive(Eq, Debug)
pub struct SolveStats {
  mut decisions : Int32
  mut propagations : Int32
  mut conflicts : Int32
  mut backtracks : Int32
  mut incompatibilities : Int32
}

///|
fn SolveStats::new() -> SolveStats {
  {
    decisions: 0,
    propagations: 0,
    conflicts: 0,
    backtracks: 0,
    incompatibilities: 0,
  }
}

///|
/// Unsolvable conflict artifact containing the full incompatibility store and
/// root conflict ID for building human-readable derivation trees and diagrams.
#derive(Debug)
pub struct SolveFailure[P, V] {
  root : P
  root_version : V
  root_incompat_id : Int32
  incompatibilities : Array[Incompatibility[P, V]]
  stats : SolveStats
}

///|
/// Outcome of running the PubGrub version solver.
#derive(Debug)
pub(all) enum SolveResult[P, V] {
  Solved(Map[P, V], SolveStats)
  NoSolution(SolveFailure[P, V])
}

///|
/// Internal mutable solver state implementing Natalie Weizenbaum's PubGrub
/// CDCL algorithm.
priv struct SolverState[P, V] {
  root : P
  root_version : V
  provider : Provider[P, V]
  ps : PartialSolution[P, V]
  store : Array[Incompatibility[P, V]]
  by_pkg : Map[P, Array[Int32]]
  fetched : Map[P, Array[V]]
  stats : SolveStats
}

///|
fn[P : Hash + Eq, V] SolverState::new(
  provider : Provider[P, V],
  root : P,
  root_version : V,
) -> SolverState[P, V] {
  {
    root,
    root_version,
    provider,
    ps: PartialSolution::new(),
    store: [],
    by_pkg: Map([]),
    fetched: Map([]),
    stats: SolveStats::new(),
  }
}

///|
fn[P : Hash + Eq, V] SolverState::add_incompatibility(
  self : SolverState[P, V],
  inc : Incompatibility[P, V],
) -> Int32 {
  let id = self.store.length()
  self.store.push(inc)
  self.stats.incompatibilities += 1
  for pkg, _ in inc.terms {
    match self.by_pkg.get(pkg) {
      Some(ids) => ids.push(id)
      None => self.by_pkg[pkg] = [id]
    }
  }
  id
}

///|
fn[P : Hash + Eq, V : Eq] SolverState::already_fetched(
  self : SolverState[P, V],
  pkg : P,
  ver : V,
) -> Bool {
  match self.fetched.get(pkg) {
    None => false
    Some(vs) => {
      for existing in vs {
        if existing == ver {
          return true
        }
      }
      false
    }
  }
}

///|
fn[P : Hash + Eq, V] SolverState::mark_fetched(
  self : SolverState[P, V],
  pkg : P,
  ver : V,
) -> Unit {
  match self.fetched.get(pkg) {
    Some(vs) => vs.push(ver)
    None => self.fetched[pkg] = [ver]
  }
}

///|
/// Resolve two incompatibilities `cur_id` and `cause_id` on shared package `sat_pkg`.
fn[P : Hash + Eq, V : Compare] SolverState::merge_incompatibilities(
  self : SolverState[P, V],
  cur_id : Int32,
  cause_id : Int32,
  sat_pkg : P,
) -> Int32 {
  let cur = self.store[cur_id]
  let cause = self.store[cause_id]
  let merged : Map[P, Term[V]] = Map([])
  for pkg, term in cur.terms {
    if pkg != sat_pkg {
      merged[pkg] = term
    }
  }
  for pkg, term in cause.terms {
    if pkg != sat_pkg {
      match merged.get(pkg) {
        Some(existing) => merged[pkg] = existing.intersection(term)
        None => merged[pkg] = term
      }
    }
  }
  match (cur.terms.get(sat_pkg), cause.terms.get(sat_pkg)) {
    (Some(t1), Some(t2)) => {
      let combined = t1.union(t2)
      if !combined.is_tautology() {
        merged[sat_pkg] = combined
      }
    }
    (Some(t1), None) => if !t1.is_tautology() { merged[sat_pkg] = t1 }
    (None, Some(t2)) => if !t2.is_tautology() { merged[sat_pkg] = t2 }
    (None, None) => ()
  }
  self.add_incompatibility(Incompatibility::derived(merged, cur_id, cause_id))
}

///|
/// CDCL conflict resolution: given a satisfied incompatibility `conflict_id`,
/// repeatedly resolve the most recent derivation at the conflict decision level
/// until we either derive a terminal root conflict (`Err(root_id)`) or find an
/// asserting incompatibility that becomes unit-propagable after backtracking
/// (`Ok((learned_id, target_pkg))`).
fn[P : Hash + Eq, V : Compare] SolverState::resolve_conflict(
  self : SolverState[P, V],
  conflict_id : Int32,
) -> Result[(Int32, P), Int32] {
  self.stats.conflicts += 1
  let mut cur_id = conflict_id
  while !self.store[cur_id].is_terminal(self.root, self.root_version) {
    let cur = self.store[cur_id]
    // Locate the most recent satisfier across all terms in `cur`.
    let mut sat_pkg_opt : P? = None
    let mut sat_term_opt : Term[V]? = None
    let mut sat_idx = -1
    let mut prev_level = 0
    for pkg, term in cur.terms {
      let idx = match self.ps.earliest_satisfier(pkg, term) {
        Some(i) => i
        None =>
          // Should never happen for a satisfied incompatibility; guard defensively.
          continue
      }
      if idx > sat_idx {
        if sat_idx >= 0 {
          let old_lvl = self.ps.assignments[sat_idx].decision_level
          if old_lvl > prev_level {
            prev_level = old_lvl
          }
        }
        sat_idx = idx
        sat_pkg_opt = Some(pkg)
        sat_term_opt = Some(term)
      } else {
        let lvl = self.ps.assignments[idx].decision_level
        if lvl > prev_level {
          prev_level = lvl
        }
      }
    }
    let (sat_pkg, sat_term) = match (sat_pkg_opt, sat_term_opt) {
      (Some(p), Some(t)) => (p, t)
      _ => return Err(cur_id)
    }
    let satisfier = self.ps.assignments[sat_idx]
    let sat_level = satisfier.decision_level
    // If `satisfier.term` alone does not imply `sat_term`, find the earlier
    // assignment on `sat_pkg` that satisfied the residual `¬satisfier.term ∨ sat_term`.
    let diff_needed = satisfier.term.negate().union(sat_term)
    if !diff_needed.is_tautology() {
      match self.ps.earliest_satisfier(sat_pkg, diff_needed) {
        Some(diff_idx) => {
          let diff_lvl = self.ps.assignments[diff_idx].decision_level
          if diff_lvl > prev_level {
            prev_level = diff_lvl
          }
        }
        None => ()
      }
    }
    match satisfier.kind {
      Decision(_) => {
        self.ps.backtrack(prev_level)
        self.stats.backtracks += 1
        return Ok((cur_id, sat_pkg))
      }
      Derivation(cause_id) =>
        if prev_level < sat_level {
          self.ps.backtrack(prev_level)
          self.stats.backtracks += 1
          return Ok((cur_id, sat_pkg))
        } else {
          cur_id = self.merge_incompatibilities(cur_id, cause_id, sat_pkg)
        }
    }
  }
  Err(cur_id)
}

///|
/// Propagate unit derivations starting from `initial_pkg` until fixpoint or
/// unsolvable conflict.
fn[P : Hash + Eq, V : Compare] SolverState::unit_propagate(
  self : SolverState[P, V],
  initial_pkg : P,
) -> Result[Unit, Int32] {
  let changed : Array[P] = [initial_pkg]
  while !changed.is_empty() {
    let pkg = match changed.pop() {
      Some(p) => p
      None => break
    }
    let ids = match self.by_pkg.get(pkg) {
      Some(list) => list.copy()
      None => continue
    }
    let mut i = ids.length() - 1
    while i >= 0 {
      let id = ids[i]
      let inc = self.store[id]
      match inc.relation(fn(p) { self.ps.term_of(p) }) {
        Satisfied =>
          match self.resolve_conflict(id) {
            Err(root_conflict_id) => return Err(root_conflict_id)
            Ok((learned_id, target_pkg)) => {
              let learned = self.store[learned_id]
              match learned.terms.get(target_pkg) {
                Some(t) => {
                  self.ps.add_derivation(target_pkg, t.negate(), learned_id)
                  self.stats.propagations += 1
                  changed.clear()
                  changed.push(target_pkg)
                  break
                }
                None => return Err(learned_id)
              }
            }
          }
        AlmostSatisfied(target_pkg) =>
          match inc.terms.get(target_pkg) {
            Some(t) => {
              self.ps.add_derivation(target_pkg, t.negate(), id)
              self.stats.propagations += 1
              changed.push(target_pkg)
            }
            None => ()
          }
        Contradicted | Inconclusive => ()
      }
      i -= 1
    }
  }
  Ok(())
}

///|
/// Choose the next undecided package and either decide a version or record a
/// blocking incompatibility (`NoVersions` / `Unavailable` / conflicting dependency).
///
/// Returns `Ok(Some(pkg))` to continue propagation from `pkg`, `Ok(None)` when
/// all required packages have been decided, or `Err(root_id)` if unsolvable.
fn[P : Hash + Eq + Compare, V : Compare + Eq] SolverState::choose_next_step(
  self : SolverState[P, V],
) -> Result[P?, Int32] {
  let undecided = self.ps.undecided_packages()
  if undecided.is_empty() {
    return Ok(None)
  }
  // Pick highest-priority package (deterministic tie-break by package Compare order).
  let mut best_pkg = undecided[0].0
  let mut best_range = undecided[0].1
  let mut best_prio = (self.provider.prioritize)(best_pkg, best_range)
  for i = 1; i < undecided.length(); i = i + 1 {
    let (pkg, range) = undecided[i]
    let prio = (self.provider.prioritize)(pkg, range)
    if prio > best_prio ||
      (prio == best_prio && Compare::compare(pkg, best_pkg) < 0) {
      best_pkg = pkg
      best_range = range
      best_prio = prio
    }
  }
  // Ask provider for a version in `best_range`.
  let ver = match (self.provider.choose_version)(best_pkg, best_range) {
    Some(v) => v
    None => {
      ignore(
        self.add_incompatibility(
          Incompatibility::no_versions(best_pkg, best_range),
        ),
      )
      return Ok(Some(best_pkg))
    }
  }
  // Fetch dependencies once per `(best_pkg, ver)` and avoid committing a
  // decision if any dependency immediately contradicts the partial solution.
  let mut has_conflict = false
  if !self.already_fetched(best_pkg, ver) {
    self.mark_fetched(best_pkg, ver)
    match (self.provider.get_dependencies)(best_pkg, ver) {
      Unavailable(reason) => {
        ignore(
          self.add_incompatibility(
            Incompatibility::unavailable(
              best_pkg,
              @ranges.Range::singleton(ver),
              reason,
            ),
          ),
        )
        return Ok(Some(best_pkg))
      }
      Available(deps) => {
        let ver_range = @ranges.Range::singleton(ver)
        for dep in deps {
          let (dep_pkg, dep_range) = dep
          if dep_pkg == best_pkg {
            if !dep_range.contains(ver) {
              ignore(
                self.add_incompatibility(
                  Incompatibility::unavailable(
                    best_pkg, ver_range, "unsatisfiable self-dependency",
                  ),
                ),
              )
              has_conflict = true
            }
            continue
          }
          let inc = Incompatibility::from_dependency(
            best_pkg, ver_range, dep_pkg, dep_range,
          )
          let inc_id = self.add_incompatibility(inc)
          // Check if `dep_pkg` already contradicts `dep_range` (avoiding conflict during decision).
          match self.store[inc_id].relation(fn(p) { self.ps.term_of(p) }) {
            Satisfied | AlmostSatisfied(_) =>
              // If dep_pkg already satisfies `Negative(dep_range)`, `inc` is already
              // `AlmostSatisfied(best_pkg)` or `Satisfied` — skip decision and propagate!
              match self.ps.term_of(dep_pkg) {
                Some(dep_term) =>
                  if dep_term.subset_of(Negative(dep_range)) {
                    has_conflict = true
                  }
                None => if dep_range.is_empty() { has_conflict = true }
              }
            Contradicted | Inconclusive => ()
          }
        }
      }
    }
  }
  if !has_conflict {
    self.ps.decide(best_pkg, ver)
    self.stats.decisions += 1
  }
  Ok(Some(best_pkg))
}

///|
/// Run the PubGrub CDCL version solver for `(root, root_version)` against `provider`.
pub fn[P : Hash + Eq + Compare, V : Compare + Eq] resolve(
  provider : Provider[P, V],
  root : P,
  root_version : V,
) -> SolveResult[P, V] {
  let state = SolverState::new(provider, root, root_version)
  // Seed the root incompatibility `{ not root@root_version }`.
  ignore(
    state.add_incompatibility(Incompatibility::from_root(root, root_version)),
  )
  let mut next_pkg : P? = Some(root)
  while true {
    match next_pkg {
      None => return Solved(state.ps.extract_solution(), state.stats)
      Some(pkg) =>
        match state.unit_propagate(pkg) {
          Err(root_conflict_id) =>
            return NoSolution({
              root,
              root_version,
              root_incompat_id: root_conflict_id,
              incompatibilities: state.store,
              stats: state.stats,
            })
          Ok(_) =>
            match state.choose_next_step() {
              Err(root_conflict_id) =>
                return NoSolution({
                  root,
                  root_version,
                  root_incompat_id: root_conflict_id,
                  incompatibilities: state.store,
                  stats: state.stats,
                })
              Ok(next) => next_pkg = next
            }
        }
    }
  }
  // Unreachable, satisfies total return analysis.
  Solved(state.ps.extract_solution(), state.stats)
}

///|
/// Independently verify that `solution` is a valid, complete, and minimal
/// (reachable from `root`) dependency assignment under `provider`.
pub fn[P : Hash + Eq + Show, V : Compare + Eq + Show] verify_solution(
  provider : Provider[P, V],
  root : P,
  root_version : V,
  solution : Map[P, V],
) -> Result[Unit, String] {
  match solution.get(root) {
    None => return Err("root package is missing from solution")
    Some(v) =>
      if v != root_version {
        return Err(
          "root version mismatch: expected " +
          Show::to_string(root_version) +
          ", got " +
          Show::to_string(v),
        )
      }
  }
  // BFS from root to verify every dependency is satisfied and no orphan packages exist.
  let visited : Map[P, Bool] = Map([])
  let queue : Array[P] = [root]
  visited[root] = true
  let mut head = 0
  while head < queue.length() {
    let pkg = queue[head]
    head += 1
    let ver = match solution.get(pkg) {
      Some(v) => v
      None => return Err("missing required package " + Show::to_string(pkg))
    }
    match (provider.get_dependencies)(pkg, ver) {
      Unavailable(reason) =>
        return Err(
          "selected unavailable version " +
          Show::to_string(pkg) +
          "@" +
          Show::to_string(ver) +
          ": " +
          reason,
        )
      Available(deps) =>
        for dep in deps {
          let (dep_pkg, dep_range) = dep
          match solution.get(dep_pkg) {
            None =>
              return Err(
                Show::to_string(pkg) +
                "@" +
                Show::to_string(ver) +
                " requires missing package " +
                Show::to_string(dep_pkg),
              )
            Some(dep_ver) => {
              if !dep_range.contains(dep_ver) {
                return Err(
                  Show::to_string(pkg) +
                  "@" +
                  Show::to_string(ver) +
                  " requires " +
                  Show::to_string(dep_pkg) +
                  " " +
                  dep_range.to_string() +
                  ", but got " +
                  Show::to_string(dep_ver),
                )
              }
              if !visited.contains(dep_pkg) {
                visited[dep_pkg] = true
                queue.push(dep_pkg)
              }
            }
          }
        }
    }
  }
  if visited.length() != solution.length() {
    return Err("solution contains unreachable orphan packages")
  }
  Ok(())
}
