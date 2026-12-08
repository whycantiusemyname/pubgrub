///|
test "basic range constructors and membership" {
  let empty : @ranges.Range[Int32] = @ranges.Range::empty()
  assert_true(empty.is_empty())
  assert_false(empty.is_full())
  assert_false(empty.contains(0))

  let full : @ranges.Range[Int32] = @ranges.Range::full()
  assert_false(full.is_empty())
  assert_true(full.is_full())
  assert_true(full.contains(-999))
  assert_true(full.contains(999))

  let single = @ranges.Range::singleton(3)
  assert_eq(single.as_singleton(), Some(3))
  assert_true(single.contains(3))
  assert_false(single.contains(2))
  assert_false(single.contains(4))

  let half_open = @ranges.Range::between(1, 4)
  assert_true(half_open.contains(1))
  assert_true(half_open.contains(3))
  assert_false(half_open.contains(4))
  assert_false(half_open.contains(0))

  let invalid = @ranges.Range::between(5, 5)
  assert_true(invalid.is_empty())
}

///|
test "interval adjacency merging and punctured holes" {
  // [1, 2) ∪ [2, 4) == [1, 4)
  let a = @ranges.Range::between(1, 2)
  let b = @ranges.Range::between(2, 4)
  let u = a.union(b)
  assert_eq(u, @ranges.Range::between(1, 4))
  assert_eq(u.intervals().length(), 1)

  // [1, 2) ∪ (2, 4] leaves a hole at 2
  let left = @ranges.Range::from_bounds(Included(1), Excluded(2))
  let right = @ranges.Range::from_bounds(Excluded(2), Included(4))
  let punctured = left.union(right)
  assert_eq(punctured.intervals().length(), 2)
  assert_true(punctured.contains(1))
  assert_false(punctured.contains(2))
  assert_true(punctured.contains(3))
  assert_true(punctured.contains(4))

  // Complement of punctured [1, 2) ∪ (2, 4] has singleton {2} in the middle
  let comp = punctured.complement()
  assert_true(comp.contains(0))
  assert_false(comp.contains(1))
  assert_true(comp.contains(2))
  assert_false(comp.contains(3))
  assert_false(comp.contains(4))
  assert_true(comp.contains(5))
  assert_eq(comp.complement(), punctured)
}

///|
test "boolean algebra laws over diverse intervals" {
  let samples : Array[@ranges.Range[Int32]] = [
    @ranges.Range::empty(),
    @ranges.Range::full(),
    @ranges.Range::singleton(0),
    @ranges.Range::singleton(5),
    @ranges.Range::between(1, 5),
    @ranges.Range::between(3, 8),
    @ranges.Range::strictly_lower_than(2),
    @ranges.Range::higher_than(6),
    @ranges.Range::between(1, 3).union(@ranges.Range::between(5, 7)),
    @ranges.Range::singleton(2).complement(),
    @ranges.Range::from_bounds(Excluded(1), Excluded(4)),
    @ranges.Range::from_bounds(Included(2), Included(6)),
  ]
  for a in samples {
    // Involution: ~~a == a
    assert_eq(a.complement().complement(), a)
    // Identity & annihilation
    assert_eq(a.union(@ranges.Range::empty()), a)
    assert_eq(a.intersection(@ranges.Range::full()), a)
    assert_eq(a.union(@ranges.Range::full()), @ranges.Range::full())
    assert_eq(a.intersection(@ranges.Range::empty()), @ranges.Range::empty())
    // Complement laws
    assert_eq(a.union(a.complement()), @ranges.Range::full())
    assert_eq(a.intersection(a.complement()), @ranges.Range::empty())
    assert_true(a.is_disjoint(a.complement()))
    assert_true(a.is_subset(a))
    for b in samples {
      // Commutativity
      assert_eq(a.union(b), b.union(a))
      assert_eq(a.intersection(b), b.intersection(a))
      // De Morgan's laws
      assert_eq(
        a.union(b).complement(),
        a.complement().intersection(b.complement()),
      )
      assert_eq(
        a.intersection(b).complement(),
        a.complement().union(b.complement()),
      )
      // Absorption
      assert_eq(a.union(a.intersection(b)), a)
      assert_eq(a.intersection(a.union(b)), a)
      // Subset consistency with intersection
      assert_eq(a.is_subset(b), a.intersection(b) == a)
      assert_eq(a.is_disjoint(b), a.intersection(b).is_empty())
      // Difference identity
      assert_eq(a.difference(b).union(a.intersection(b)), a)
    }
  }
}

///|
test "show formatting" {
  let empty : @ranges.Range[Int32] = @ranges.Range::empty()
  assert_eq(empty.to_string(), "∅")
  let full : @ranges.Range[Int32] = @ranges.Range::full()
  assert_eq(full.to_string(), "*")
  assert_eq(@ranges.Range::singleton(2).to_string(), "2")
  assert_eq(@ranges.Range::between(1, 3).to_string(), ">=1, <3")
  assert_eq(
    @ranges.Range::between(1, 2)
    .union(@ranges.Range::higher_than(4))
    .to_string(),
    ">=1, <2 || >=4",
  )
}
