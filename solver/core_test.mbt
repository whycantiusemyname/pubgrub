///|
test "term boolean operations and relations" {
  let p1 : @solver.Term[Int32] = Positive(@ranges.Range::between(1, 5))
  let p2 : @solver.Term[Int32] = Positive(@ranges.Range::between(3, 8))
  let n1 : @solver.Term[Int32] = Negative(@ranges.Range::between(3, 6))

  assert_eq(p1.intersection(p2), Positive(@ranges.Range::between(3, 5)))
  assert_eq(p1.intersection(n1), Positive(@ranges.Range::between(1, 3)))
  assert_eq(p1.union(p2), Positive(@ranges.Range::between(1, 8)))
  assert_eq(p1.union(n1), Negative(@ranges.Range::between(5, 6)))

  // De Morgan on Terms: ¬(a ∧ b) == ¬a ∨ ¬b
  let terms : Array[@solver.Term[Int32]] = [
    @solver.Term::any(),
    @solver.Term::empty(),
    p1,
    p2,
    n1,
    p1.negate(),
    p2.negate(),
  ]
  for a in terms {
    assert_eq(a.negate().negate(), a)
    for b in terms {
      assert_eq(a.intersection(b).negate(), a.negate().union(b.negate()))
      assert_eq(a.union(b).negate(), a.negate().intersection(b.negate()))
    }
  }

  // Relation checks
  assert_eq(
    @solver.Term::exact(2).relation(p1),
    @solver.TermRelation::Satisfied,
  )
  assert_eq(
    @solver.Term::exact(7).relation(p1),
    @solver.TermRelation::Contradicted,
  )
  assert_eq(p2.relation(p1), @solver.TermRelation::Inconclusive)
}

///|
test "incompatibility relations and partial solution backtracking" {
  let ps : @solver.PartialSolution[String, Int32] = @solver.PartialSolution::new()
  ps.add_derivation("root", @solver.Term::exact(1), 0)
  ps.decide("a", 2)
  ps.add_derivation("b", Positive(@ranges.Range::between(1, 4)), 1)

  let dep_inc = @solver.Incompatibility::from_dependency(
    "a",
    @ranges.Range::singleton(2),
    "b",
    @ranges.Range::between(1, 4),
  )
  assert_eq(
    dep_inc.relation(fn(p) { ps.term_of(p) }),
    @solver.IncompatRelation::Contradicted,
  )

  let conflict_inc = @solver.Incompatibility::from_dependency(
    "a",
    @ranges.Range::singleton(2),
    "b",
    @ranges.Range::between(5, 9),
  )
  assert_eq(
    conflict_inc.relation(fn(p) { ps.term_of(p) }),
    @solver.IncompatRelation::Satisfied,
  )

  // Backtrack to level 0 removes decision on `a` and derivation on `b`
  ps.backtrack(0)
  assert_eq(ps.decision_level, 0)
  assert_eq(ps.decision_of("a"), None)
  assert_eq(ps.term_of("b"), None)
  assert_eq(ps.term_of("root"), Some(@solver.Term::exact(1)))
}
