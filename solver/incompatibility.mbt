///|
/// Provenance describing why an incompatibility exists.
#derive(Eq, Debug)
pub(all) enum IncompatCause[P, V] {
  /// Root package must be selected at the requested version: `{ not root@v }`.
  FromRoot(P, V)
  /// No available version of `pkg` lies in `range`: `{ pkg ∈ range }`.
  NoVersions(P, @ranges.Range[V])
  /// Every version of `pkg ∈ r1` depends on `dep ∈ r2`: `{ pkg ∈ r1, not dep ∈ r2 }`.
  FromDependency(P, @ranges.Range[V], P, @ranges.Range[V])
  /// Versions of `pkg ∈ range` are unavailable for an external reason (e.g. yanked).
  Unavailable(P, @ranges.Range[V], String)
  /// Derived internally by CDCL conflict resolution of two incompatibilities (by store ID).
  FromConflictResolution(Int32, Int32)
}

///|
/// An incompatibility asserts that the conjunction of all `(pkg, term)` pairs
/// in `terms` cannot simultaneously hold in any valid solution.
#derive(Debug)
pub struct Incompatibility[P, V] {
  terms : Map[P, Term[V]]
  cause : IncompatCause[P, V]
}

///|
/// Create the root incompatibility `{ root: Negative({ver}) }`.
pub fn[P : Hash + Eq, V] Incompatibility::from_root(
  root : P,
  ver : V,
) -> Incompatibility[P, V] {
  let terms : Map[P, Term[V]] = Map([])
  terms[root] = Negative(@ranges.Range::singleton(ver))
  { terms, cause: FromRoot(root, ver), }
}

///|
/// Create a no-versions incompatibility `{ pkg: Positive(range) }`.
pub fn[P : Hash + Eq, V] Incompatibility::no_versions(
  pkg : P,
  range : @ranges.Range[V],
) -> Incompatibility[P, V] {
  let terms : Map[P, Term[V]] = Map([])
  terms[pkg] = Positive(range)
  { terms, cause: NoVersions(pkg, range), }
}

///|
/// Create an external unavailability incompatibility `{ pkg: Positive(range) }`.
pub fn[P : Hash + Eq, V] Incompatibility::unavailable(
  pkg : P,
  range : @ranges.Range[V],
  reason : String,
) -> Incompatibility[P, V] {
  let terms : Map[P, Term[V]] = Map([])
  terms[pkg] = Positive(range)
  { terms, cause: Unavailable(pkg, range, reason), }
}

///|
/// Create a dependency incompatibility `{ pkg: Positive(pkg_range), dep: Negative(dep_range) }`.
/// If `dep_range` is empty (impossible dependency), simplifies to `{ pkg: Positive(pkg_range) }`.
pub fn[P : Hash + Eq, V] Incompatibility::from_dependency(
  pkg : P,
  pkg_range : @ranges.Range[V],
  dep : P,
  dep_range : @ranges.Range[V],
) -> Incompatibility[P, V] {
  let terms : Map[P, Term[V]] = Map([])
  terms[pkg] = Positive(pkg_range)
  if !dep_range.is_empty() {
    terms[dep] = Negative(dep_range)
  }
  { terms, cause: FromDependency(pkg, pkg_range, dep, dep_range), }
}

///|
/// Create a derived incompatibility from resolving two incompatibilities `id1` and `id2`.
pub fn[P, V] Incompatibility::derived(
  terms : Map[P, Term[V]],
  id1 : Int32,
  id2 : Int32,
) -> Incompatibility[P, V] {
  { terms, cause: FromConflictResolution(id1, id2), }
}

///|
/// Return `true` iff this incompatibility proves no solution exists for `(root, root_ver)`.
/// That happens iff `terms` is empty, or contains only `{ root: Positive(r) }` with `root_ver ∈ r`.
pub fn[P : Hash + Eq, V : Compare] Incompatibility::is_terminal(
  self : Incompatibility[P, V],
  root : P,
  root_ver : V,
) -> Bool {
  if self.terms.is_empty() {
    return true
  }
  if self.terms.length() == 1 {
    match self.terms.get(root) {
      Some(Positive(r)) => r.contains(root_ver)
      _ => false
    }
  } else {
    false
  }
}

///|
/// Relation of a partial solution to an `Incompatibility`.
#derive(Eq, Debug)
pub(all) enum IncompatRelation[P] {
  /// Every term in the incompatibility is satisfied -> conflict!
  Satisfied
  /// All terms except one package `p` are satisfied, and `p` is inconclusive -> unit propagation!
  AlmostSatisfied(P)
  /// At least one term is contradicted -> incompatibility cannot fire.
  Contradicted
  /// Two or more terms are inconclusive.
  Inconclusive
}

///|
/// Evaluate how the partial solution (queried via `lookup_term`) relates to `self`.
pub fn[P, V : Compare] Incompatibility::relation(
  self : Incompatibility[P, V],
  lookup_term : (P) -> Term[V]?,
) -> IncompatRelation[P] {
  let mut inconclusive_pkg : P? = None
  for pkg, term in self.terms {
    let sol_term = match lookup_term(pkg) {
      Some(t) => t
      None => Term::any()
    }
    match sol_term.relation(term) {
      Satisfied => ()
      Contradicted => return Contradicted
      Inconclusive =>
        match inconclusive_pkg {
          None => inconclusive_pkg = Some(pkg)
          Some(_) => return Inconclusive
        }
    }
  }
  match inconclusive_pkg {
    None => Satisfied
    Some(p) => AlmostSatisfied(p)
  }
}

///|
/// Format an incompatibility as a compact debug/prose statement.
pub fn[P : Show, V : Show + Eq] Incompatibility::format_terms(
  self : Incompatibility[P, V],
) -> String {
  if self.terms.is_empty() {
    return "∅ (version solving failed)"
  }
  let buf = StringBuilder()
  let mut first = true
  for pkg, term in self.terms {
    if !first {
      buf.write_string(" and ")
    }
    first = false
    buf.write_string(Show::to_string(pkg))
    buf.write_char(' ')
    buf.write_string(term.to_string())
  }
  buf.to_string()
}
