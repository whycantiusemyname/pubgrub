///|
/// Kind of assignment recorded in the `PartialSolution` trail.
#derive(Eq, Debug)
pub(all) enum AssignmentKind[V] {
  /// An explicit version decision `pkg == ver`.
  Decision(V)
  /// A unit-propagated derivation caused by incompatibility `cause_id`.
  Derivation(Int32)
}

///|
/// A single chronological entry in the partial solution's assignment trail.
#derive(Eq, Debug)
pub struct Assignment[P, V] {
  pkg : P
  term : Term[V]
  decision_level : Int32
  kind : AssignmentKind[V]
}

///|
/// Maintains the chronological trail of decisions and derivations, plus the
/// intersection of all active terms per package for O(1) relation checks.
pub struct PartialSolution[P, V] {
  /// Chronological assignment stack (index = assignment time).
  assignments : Array[Assignment[P, V]]
  /// Current decision level (0 = root/unconditional derivations; >= 1 = decisions).
  mut decision_level : Int32
  /// Current intersected term for each active package.
  current_terms : Map[P, Term[V]]
  /// Packages with an active `Decision(v)`.
  decisions : Map[P, V]
  /// Packages whose current term is `Positive(_)` and that have no decision yet.
  undecided_order : Array[P]
}

///|
/// Create an empty `PartialSolution`.
pub fn[P : Hash + Eq, V] PartialSolution::new() -> PartialSolution[P, V] {
  {
    assignments: [],
    decision_level: 0,
    current_terms: Map([]),
    decisions: Map([]),
    undecided_order: [],
  }
}

///|
/// Return the current intersected term for `pkg`, if any assignments exist.
pub fn[P : Hash + Eq, V] PartialSolution::term_of(
  self : PartialSolution[P, V],
  pkg : P,
) -> Term[V]? {
  self.current_terms.get(pkg)
}

///|
/// Return the decided version of `pkg`, if decided.
pub fn[P : Hash + Eq, V] PartialSolution::decision_of(
  self : PartialSolution[P, V],
  pkg : P,
) -> V? {
  self.decisions.get(pkg)
}

///|
/// Record a new decision `pkg = ver`, incrementing `decision_level`.
pub fn[P : Hash + Eq, V : Compare] PartialSolution::decide(
  self : PartialSolution[P, V],
  pkg : P,
  ver : V,
) -> Unit {
  self.decision_level += 1
  let term = Term::exact(ver)
  let next_term = match self.current_terms.get(pkg) {
    Some(prev) => prev.intersection(term)
    None => term
  }
  self.current_terms[pkg] = next_term
  self.decisions[pkg] = ver
  self.assignments.push({
    pkg,
    term,
    decision_level: self.decision_level,
    kind: Decision(ver),
  })
}

///|
/// Record a unit-propagated derivation `(pkg, term)` justified by `cause_id`
/// at the current decision level.
pub fn[P : Hash + Eq, V : Compare] PartialSolution::add_derivation(
  self : PartialSolution[P, V],
  pkg : P,
  term : Term[V],
  cause_id : Int32,
) -> Unit {
  let prev_opt = self.current_terms.get(pkg)
  let next_term = match prev_opt {
    Some(prev) => prev.intersection(term)
    None => term
  }
  let was_positive = match prev_opt {
    Some(t) => t.is_positive()
    None => false
  }
  self.current_terms[pkg] = next_term
  if !was_positive && next_term.is_positive() && !self.decisions.contains(pkg) {
    self.undecided_order.push(pkg)
  }
  self.assignments.push({
    pkg,
    term,
    decision_level: self.decision_level,
    kind: Derivation(cause_id),
  })
}

///|
/// Return all currently undecided packages that have a positive requirement.
/// Each returned pair is `(pkg, allowed_range)`.
pub fn[P : Hash + Eq, V] PartialSolution::undecided_packages(
  self : PartialSolution[P, V],
) -> Array[(P, @ranges.Range[V])] {
  let out : Array[(P, @ranges.Range[V])] = []
  let seen : Map[P, Bool] = Map([])
  for pkg in self.undecided_order {
    if seen.contains(pkg) || self.decisions.contains(pkg) {
      continue
    }
    match self.current_terms.get(pkg) {
      Some(Positive(r)) => {
        seen[pkg] = true
        out.push((pkg, r))
      }
      _ => ()
    }
  }
  out
}

///|
/// Find the earliest assignment index (0-based in `self.assignments`) at which
/// the cumulative term of `pkg` satisfies `target`.
///
/// Returns `Some(index)` if satisfied, or `None` if `target` is a tautology or
/// not satisfied by the trail.
pub fn[P : Eq, V : Compare] PartialSolution::earliest_satisfier(
  self : PartialSolution[P, V],
  pkg : P,
  target : Term[V],
) -> Int32? {
  if target.is_tautology() {
    return None
  }
  let mut acc : Term[V] = Term::any()
  for i = 0; i < self.assignments.length(); i = i + 1 {
    let a = self.assignments[i]
    if a.pkg == pkg {
      acc = acc.intersection(a.term)
      if acc.subset_of(target) {
        return Some(i)
      }
    }
  }
  None
}

///|
/// Backtrack to `target_level`, discarding all assignments with
/// `decision_level > target_level` and rebuilding `current_terms`, `decisions`,
/// and `undecided_order` cleanly.
pub fn[P : Hash + Eq, V : Compare] PartialSolution::backtrack(
  self : PartialSolution[P, V],
  target_level : Int32,
) -> Unit {
  while !self.assignments.is_empty() {
    let last = self.assignments[self.assignments.length() - 1]
    if last.decision_level > target_level {
      ignore(self.assignments.pop())
    } else {
      break
    }
  }
  self.decision_level = target_level
  self.current_terms.clear()
  self.decisions.clear()
  self.undecided_order.clear()
  for a in self.assignments {
    let prev_opt = self.current_terms.get(a.pkg)
    let next_term = match prev_opt {
      Some(prev) => prev.intersection(a.term)
      None => a.term
    }
    let was_positive = match prev_opt {
      Some(t) => t.is_positive()
      None => false
    }
    self.current_terms[a.pkg] = next_term
    match a.kind {
      Decision(v) => self.decisions[a.pkg] = v
      Derivation(_) =>
        if !was_positive &&
          next_term.is_positive() &&
          !self.decisions.contains(a.pkg) {
          self.undecided_order.push(a.pkg)
        }
    }
  }
}

///|
/// Extract a copy of all decided `(pkg, version)` pairs.
pub fn[P, V] PartialSolution::extract_solution(
  self : PartialSolution[P, V],
) -> Map[P, V] {
  self.decisions.copy()
}
