///|
/// A logical assertion about a single package's selected version.
///
/// - `Positive(r)`: the package MUST be selected with some version `v ∈ r`.
/// - `Negative(r)`: the package is EITHER not selected, OR selected with `v ∉ r`.
#derive(Eq, Debug)
pub(all) enum Term[V] {
  Positive(@ranges.Range[V])
  Negative(@ranges.Range[V])
}

///|
/// Return the tautological term `Negative(∅)` ("either not selected or any version").
pub fn[V] Term::any() -> Term[V] {
  Negative(@ranges.Range::empty())
}

///|
/// Return the unsatisfiable term `Positive(∅)`.
pub fn[V] Term::empty() -> Term[V] {
  Positive(@ranges.Range::empty())
}

///|
/// Return `Positive(Range::singleton(v))`.
pub fn[V] Term::exact(v : V) -> Term[V] {
  Positive(@ranges.Range::singleton(v))
}

///|
/// Return `true` iff this term is a `Positive(_)` term.
pub fn[V] Term::is_positive(self : Term[V]) -> Bool {
  match self {
    Positive(_) => true
    Negative(_) => false
  }
}

///|
/// Return `true` iff this term is the tautology `Negative(∅)`.
pub fn[V] Term::is_tautology(self : Term[V]) -> Bool {
  match self {
    Negative(r) => r.is_empty()
    Positive(_) => false
  }
}

///|
/// Return `true` iff this term is the contradiction `Positive(∅)`.
pub fn[V] Term::is_empty(self : Term[V]) -> Bool {
  match self {
    Positive(r) => r.is_empty()
    Negative(_) => false
  }
}

///|
/// Return the underlying `Range[V]` if positive, or `None` if negative.
pub fn[V] Term::positive_range(self : Term[V]) -> @ranges.Range[V]? {
  match self {
    Positive(r) => Some(r)
    Negative(_) => None
  }
}

///|
/// Logical negation: `¬Positive(r) = Negative(r)`, `¬Negative(r) = Positive(r)`.
pub fn[V] Term::negate(self : Term[V]) -> Term[V] {
  match self {
    Positive(r) => Negative(r)
    Negative(r) => Positive(r)
  }
}

///|
/// Logical conjunction (`self ∧ other`): versions/states satisfying both terms.
pub fn[V : Compare] Term::intersection(
  self : Term[V],
  other : Term[V],
) -> Term[V] {
  match (self, other) {
    (Positive(r1), Positive(r2)) => Positive(r1.intersection(r2))
    (Positive(r1), Negative(r2)) => Positive(r1.difference(r2))
    (Negative(r1), Positive(r2)) => Positive(r2.difference(r1))
    (Negative(r1), Negative(r2)) => Negative(r1.union(r2))
  }
}

///|
/// Logical disjunction (`self ∨ other`): versions/states satisfying either term.
pub fn[V : Compare] Term::union(self : Term[V], other : Term[V]) -> Term[V] {
  match (self, other) {
    (Positive(r1), Positive(r2)) => Positive(r1.union(r2))
    (Positive(r1), Negative(r2)) => Negative(r2.difference(r1))
    (Negative(r1), Positive(r2)) => Negative(r1.difference(r2))
    (Negative(r1), Negative(r2)) => Negative(r1.intersection(r2))
  }
}

///|
/// Check whether `self` implies `other` (`self ⊆ other`).
pub fn[V : Compare] Term::subset_of(self : Term[V], other : Term[V]) -> Bool {
  match (self, other) {
    (Positive(r1), Positive(r2)) => r1.is_subset(r2)
    (Positive(r1), Negative(r2)) => r1.is_disjoint(r2)
    (Negative(_), Positive(_)) => false
    (Negative(r1), Negative(r2)) => r2.is_subset(r1)
  }
}

///|
/// Check whether `self` and `other` are mutually contradictory (`self ∧ other = ⊥`).
pub fn[V : Compare] Term::is_disjoint(self : Term[V], other : Term[V]) -> Bool {
  self.subset_of(other.negate())
}

///|
/// Check whether a concrete selected version `v` satisfies this term.
pub fn[V : Compare] Term::contains(self : Term[V], v : V) -> Bool {
  match self {
    Positive(r) => r.contains(v)
    Negative(r) => !r.contains(v)
  }
}

///|
/// Relation of an accumulated assignment term `self` to a target term `other`.
#derive(Eq, Debug)
pub(all) enum TermRelation {
  Satisfied
  Contradicted
  Inconclusive
}

///|
/// Determine whether `self` satisfies, contradicts, or is inconclusive w.r.t. `other`.
pub fn[V : Compare] Term::relation(
  self : Term[V],
  other : Term[V],
) -> TermRelation {
  if self.subset_of(other) {
    Satisfied
  } else if self.is_disjoint(other) {
    Contradicted
  } else {
    Inconclusive
  }
}

///|
pub impl[V : Show + Eq] Show for Term[V] with fn output(self, logger) {
  match self {
    Positive(r) => Show::output(r, logger)
    Negative(r) =>
      if r.is_full() {
        logger.write_string("not selected")
      } else {
        logger.write_string("not (")
        Show::output(r, logger)
        logger.write_char(')')
      }
  }
}

///|
pub fn[V : Show + Eq] Term::to_string(self : Term[V]) -> String {
  Show::to_string(self)
}
