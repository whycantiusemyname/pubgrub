///|
/// Endpoint bound of a contiguous interval over a totally ordered version type `V`.
#derive(Eq, Debug)
pub(all) enum Bound[V] {
  Unbounded
  Included(V)
  Excluded(V)
}

///|
/// A single non-empty interval `(lower, upper)`.
#derive(Eq, Debug)
pub struct Interval[V] {
  lower : Bound[V]
  upper : Bound[V]
}

///|
/// Canonical set of versions represented as a sorted array of disjoint,
/// non-adjacent, non-empty intervals.
///
/// Forms a complete Boolean algebra under `union`, `intersection`, and
/// `complement`, with `empty()` as bottom and `full()` as top.
#derive(Eq, Debug)
pub struct Range[V] {
  priv intervals : Array[Interval[V]]
}

///|
/// Flip an included/excluded bound (used by interval complement).
fn[V] flip_bound(b : Bound[V]) -> Bound[V] {
  match b {
    Unbounded => Unbounded
    Included(v) => Excluded(v)
    Excluded(v) => Included(v)
  }
}

///|
/// Compare two lower bounds. `Unbounded` represents -infinity.
/// At equal value `v`, `Included(v)` < `Excluded(v)` because `[v, ...` starts earlier than `(v, ...`.
fn[V : Compare] compare_lower(a : Bound[V], b : Bound[V]) -> Int32 {
  match (a, b) {
    (Unbounded, Unbounded) => 0
    (Unbounded, _) => -1
    (_, Unbounded) => 1
    (Included(x), Included(y)) => x.compare(y)
    (Excluded(x), Excluded(y)) => x.compare(y)
    (Included(x), Excluded(y)) => {
      let c = x.compare(y)
      if c == 0 {
        -1
      } else {
        c
      }
    }
    (Excluded(x), Included(y)) => {
      let c = x.compare(y)
      if c == 0 {
        1
      } else {
        c
      }
    }
  }
}

///|
/// Compare two upper bounds. `Unbounded` represents +infinity.
/// At equal value `v`, `Excluded(v)` < `Included(v)` because `..., v)` ends earlier than `..., v]`.
fn[V : Compare] compare_upper(a : Bound[V], b : Bound[V]) -> Int32 {
  match (a, b) {
    (Unbounded, Unbounded) => 0
    (Unbounded, _) => 1
    (_, Unbounded) => -1
    (Included(x), Included(y)) => x.compare(y)
    (Excluded(x), Excluded(y)) => x.compare(y)
    (Excluded(x), Included(y)) => {
      let c = x.compare(y)
      if c == 0 {
        -1
      } else {
        c
      }
    }
    (Included(x), Excluded(y)) => {
      let c = x.compare(y)
      if c == 0 {
        1
      } else {
        c
      }
    }
  }
}

///|
/// Check whether `(lower, upper)` denotes a non-empty interval.
fn[V : Compare] is_non_empty_interval(
  lower : Bound[V],
  upper : Bound[V],
) -> Bool {
  match (lower, upper) {
    (Unbounded, _) | (_, Unbounded) => true
    (Included(a), Included(b)) => a.compare(b) <= 0
    (Included(a), Excluded(b)) => a.compare(b) < 0
    (Excluded(a), Included(b)) => a.compare(b) < 0
    (Excluded(a), Excluded(b)) => a.compare(b) < 0
  }
}

///|
/// Check whether two intervals ordered by `compare_lower(a.lower, b.lower) <= 0`
/// overlap or are adjacent (i.e. leave no gap between them).
fn[V : Compare] intervals_touch_or_overlap(
  a : Interval[V],
  b : Interval[V],
) -> Bool {
  match (a.upper, b.lower) {
    (Unbounded, _) | (_, Unbounded) => true
    (Included(x), Included(y)) => x.compare(y) >= 0
    (Included(x), Excluded(y)) => x.compare(y) >= 0
    (Excluded(x), Included(y)) => x.compare(y) >= 0
    (Excluded(x), Excluded(y)) => x.compare(y) > 0
  }
}

///|
fn[V : Compare] max_lower(a : Bound[V], b : Bound[V]) -> Bound[V] {
  if compare_lower(a, b) >= 0 {
    a
  } else {
    b
  }
}

///|
fn[V : Compare] min_upper(a : Bound[V], b : Bound[V]) -> Bound[V] {
  if compare_upper(a, b) <= 0 {
    a
  } else {
    b
  }
}

///|
fn[V : Compare] max_upper(a : Bound[V], b : Bound[V]) -> Bound[V] {
  if compare_upper(a, b) >= 0 {
    a
  } else {
    b
  }
}

///|
/// Return the empty version set.
pub fn[V] Range::empty() -> Range[V] {
  { intervals: [], }
}

///|
/// Return the universal version set containing every version.
pub fn[V] Range::full() -> Range[V] {
  { intervals: [{ lower: Unbounded, upper: Unbounded, }], }
}

///|
/// Return the singleton set `{v}`.
pub fn[V] Range::singleton(v : V) -> Range[V] {
  { intervals: [{ lower: Included(v), upper: Included(v), }], }
}

///|
/// Return the set `{x | x < v}`.
pub fn[V] Range::strictly_lower_than(v : V) -> Range[V] {
  { intervals: [{ lower: Unbounded, upper: Excluded(v), }], }
}

///|
/// Return the set `{x | x <= v}`.
pub fn[V] Range::lower_than(v : V) -> Range[V] {
  { intervals: [{ lower: Unbounded, upper: Included(v), }], }
}

///|
/// Return the set `{x | x >= v}`.
pub fn[V] Range::higher_than(v : V) -> Range[V] {
  { intervals: [{ lower: Included(v), upper: Unbounded, }], }
}

///|
/// Return the set `{x | x > v}`.
pub fn[V] Range::strictly_higher_than(v : V) -> Range[V] {
  { intervals: [{ lower: Excluded(v), upper: Unbounded, }], }
}

///|
/// Return the half-open interval `[low, high)`. Returns `empty()` if `low >= high`.
pub fn[V : Compare] Range::between(low : V, high : V) -> Range[V] {
  Range::from_bounds(Included(low), Excluded(high))
}

///|
/// Return the single interval `(lower, upper)`, or `empty()` if invalid/empty.
pub fn[V : Compare] Range::from_bounds(
  lower : Bound[V],
  upper : Bound[V],
) -> Range[V] {
  if is_non_empty_interval(lower, upper) {
    { intervals: [{ lower, upper, }], }
  } else {
    Range::empty()
  }
}

///|
/// Build a canonical `Range[V]` from an arbitrary collection of intervals.
pub fn[V : Compare] Range::from_intervals(raw : Array[Interval[V]]) -> Range[V] {
  let valid : Array[Interval[V]] = []
  for iv in raw {
    if is_non_empty_interval(iv.lower, iv.upper) {
      valid.push(iv)
    }
  }
  if valid.is_empty() {
    return Range::empty()
  }
  valid.sort_by(fn(a, b) {
    let c = compare_lower(a.lower, b.lower)
    if c != 0 {
      c
    } else {
      compare_upper(a.upper, b.upper)
    }
  })
  let merged : Array[Interval[V]] = [valid[0]]
  for i = 1; i < valid.length(); i = i + 1 {
    let cur = valid[i]
    let last_idx = merged.length() - 1
    let last = merged[last_idx]
    if intervals_touch_or_overlap(last, cur) {
      merged[last_idx] = {
        lower: last.lower,
        upper: max_upper(last.upper, cur.upper),
      }
    } else {
      merged.push(cur)
    }
  }
  { intervals: merged, }
}

///|
/// Return read-only view of the canonical disjoint intervals.
pub fn[V] Range::intervals(self : Range[V]) -> ArrayView[Interval[V]] {
  self.intervals[:]
}

///|
/// Return `true` iff this range contains no versions.
pub fn[V] Range::is_empty(self : Range[V]) -> Bool {
  self.intervals.is_empty()
}

///|
/// Return `true` iff this range contains all versions.
pub fn[V] Range::is_full(self : Range[V]) -> Bool {
  if self.intervals.length() != 1 {
    return false
  }
  match (self.intervals[0].lower, self.intervals[0].upper) {
    (Unbounded, Unbounded) => true
    _ => false
  }
}

///|
/// If this range is exactly a singleton `{v}`, return `Some(v)`, else `None`.
pub fn[V : Eq] Range::as_singleton(self : Range[V]) -> V? {
  if self.intervals.length() != 1 {
    return None
  }
  match (self.intervals[0].lower, self.intervals[0].upper) {
    (Included(a), Included(b)) => if a == b { Some(a) } else { None }
    _ => None
  }
}

///|
/// Check whether version `v` belongs to this range.
pub fn[V : Compare] Range::contains(self : Range[V], v : V) -> Bool {
  for iv in self.intervals {
    let lo_ok = match iv.lower {
      Unbounded => true
      Included(a) => v.compare(a) >= 0
      Excluded(a) => v.compare(a) > 0
    }
    if !lo_ok {
      // Intervals are sorted; no later interval can contain `v`.
      return false
    }
    let hi_ok = match iv.upper {
      Unbounded => true
      Included(b) => v.compare(b) <= 0
      Excluded(b) => v.compare(b) < 0
    }
    if hi_ok {
      return true
    }
  }
  false
}

///|
/// Return the Boolean complement of this range (`U \ self`).
pub fn[V] Range::complement(self : Range[V]) -> Range[V] {
  if self.intervals.is_empty() {
    return Range::full()
  }
  let out : Array[Interval[V]] = []
  let first = self.intervals[0]
  match first.lower {
    Unbounded => ()
    b => out.push({ lower: Unbounded, upper: flip_bound(b), })
  }
  for i = 0; i + 1 < self.intervals.length(); i = i + 1 {
    let cur = self.intervals[i]
    let next = self.intervals[i + 1]
    out.push({ lower: flip_bound(cur.upper), upper: flip_bound(next.lower), })
  }
  let last = self.intervals[self.intervals.length() - 1]
  match last.upper {
    Unbounded => ()
    b => out.push({ lower: flip_bound(b), upper: Unbounded, })
  }
  { intervals: out, }
}

///|
/// Return the set union `self ∪ other`.
pub fn[V : Compare] Range::union(self : Range[V], other : Range[V]) -> Range[V] {
  if self.is_empty() {
    return other
  }
  if other.is_empty() {
    return self
  }
  let combined : Array[Interval[V]] = Array(
    capacity=self.intervals.length() + other.intervals.length(),
  )
  let mut i = 0
  let mut j = 0
  while i < self.intervals.length() && j < other.intervals.length() {
    let a = self.intervals[i]
    let b = other.intervals[j]
    let next = if compare_lower(a.lower, b.lower) <= 0 {
      i += 1
      a
    } else {
      j += 1
      b
    }
    push_merged(combined, next)
  }
  while i < self.intervals.length() {
    push_merged(combined, self.intervals[i])
    i += 1
  }
  while j < other.intervals.length() {
    push_merged(combined, other.intervals[j])
    j += 1
  }
  { intervals: combined, }
}

///|
fn[V : Compare] push_merged(
  out : Array[Interval[V]],
  next : Interval[V],
) -> Unit {
  if out.is_empty() {
    out.push(next)
    return
  }
  let last_idx = out.length() - 1
  let last = out[last_idx]
  if intervals_touch_or_overlap(last, next) {
    out[last_idx] = {
      lower: last.lower,
      upper: max_upper(last.upper, next.upper),
    }
  } else {
    out.push(next)
  }
}

///|
/// Return the set intersection `self ∩ other`.
pub fn[V : Compare] Range::intersection(
  self : Range[V],
  other : Range[V],
) -> Range[V] {
  if self.is_empty() || other.is_empty() {
    return Range::empty()
  }
  let out : Array[Interval[V]] = []
  let mut i = 0
  let mut j = 0
  while i < self.intervals.length() && j < other.intervals.length() {
    let a = self.intervals[i]
    let b = other.intervals[j]
    let lo = max_lower(a.lower, b.lower)
    let hi = min_upper(a.upper, b.upper)
    if is_non_empty_interval(lo, hi) {
      out.push({ lower: lo, upper: hi, })
    }
    if compare_upper(a.upper, b.upper) <= 0 {
      i += 1
    } else {
      j += 1
    }
  }
  { intervals: out, }
}

///|
/// Return the set difference `self \ other = self ∩ complement(other)`.
pub fn[V : Compare] Range::difference(
  self : Range[V],
  other : Range[V],
) -> Range[V] {
  self.intersection(other.complement())
}

///|
/// Return `true` iff `self ∩ other == ∅`.
pub fn[V : Compare] Range::is_disjoint(
  self : Range[V],
  other : Range[V],
) -> Bool {
  self.intersection(other).is_empty()
}

///|
/// Return `true` iff `self ⊆ other`.
pub fn[V : Compare] Range::is_subset(self : Range[V], other : Range[V]) -> Bool {
  self.difference(other).is_empty()
}

///|
/// Format a single interval cleanly for human-readable reports.
fn[V : Show + Eq] format_interval(iv : Interval[V]) -> String {
  match (iv.lower, iv.upper) {
    (Unbounded, Unbounded) => "*"
    (Included(a), Included(b)) =>
      if a == b {
        Show::to_string(a)
      } else {
        ">=" + Show::to_string(a) + ", <=" + Show::to_string(b)
      }
    (Unbounded, Included(b)) => "<=" + Show::to_string(b)
    (Unbounded, Excluded(b)) => "<" + Show::to_string(b)
    (Included(a), Unbounded) => ">=" + Show::to_string(a)
    (Excluded(a), Unbounded) => ">" + Show::to_string(a)
    (Included(a), Excluded(b)) =>
      ">=" + Show::to_string(a) + ", <" + Show::to_string(b)
    (Excluded(a), Included(b)) =>
      ">" + Show::to_string(a) + ", <=" + Show::to_string(b)
    (Excluded(a), Excluded(b)) =>
      ">" + Show::to_string(a) + ", <" + Show::to_string(b)
  }
}

///|
pub impl[V : Show + Eq] Show for Range[V] with fn output(self, logger) {
  if self.intervals.is_empty() {
    logger.write_string("∅")
    return
  }
  for i = 0; i < self.intervals.length(); i = i + 1 {
    if i > 0 {
      logger.write_string(" || ")
    }
    logger.write_string(format_interval(self.intervals[i]))
  }
}

///|
/// Format this range as a human-readable string.
pub fn[V : Show + Eq] Range::to_string(self : Range[V]) -> String {
  Show::to_string(self)
}
