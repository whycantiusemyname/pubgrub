///|
/// Official PubGrub spec Example 1: No conflicts.
test "pubgrub spec: no conflicts" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [("foo", @ranges.Range::between(1, 3))])
  reg.add_version("foo", 1, [("bar", @ranges.Range::between(1, 3))])
  reg.add_version("foo", 2, [("bar", @ranges.Range::between(1, 3))])
  reg.add_version("bar", 1, [])
  reg.add_version("bar", 2, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, stats) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      assert_eq(sol.get("root"), Some(1))
      assert_eq(sol.get("foo"), Some(2))
      assert_eq(sol.get("bar"), Some(2))
      assert_eq(stats.conflicts, 0)
    }
    NoSolution(_) => fail("expected valid solution")
  }
}

///|
/// Official PubGrub spec Example 2: Avoiding conflict during decision making.
test "pubgrub spec: avoiding conflict during decision making" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [
    ("foo", @ranges.Range::between(1, 3)),
    ("bar", @ranges.Range::between(1, 3)),
  ])
  reg.add_version("foo", 1, [])
  reg.add_version("foo", 2, [("bar", @ranges.Range::between(2, 3))])
  reg.add_version("bar", 1, [])
  reg.add_version("bar", 2, [("foo", @ranges.Range::between(1, 2))])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, _stats) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      // Highest valid solution is either (foo=1, bar=2) or (foo=2, bar=1) depending on order;
      // bar@2 needs foo@1, foo@2 needs bar@2 -> mutually incompatible, so foo=1 & bar=2 works!
      assert_eq(sol.get("foo"), Some(1))
      assert_eq(sol.get("bar"), Some(2))
    }
    NoSolution(_) => fail("expected valid solution")
  }
}

///|
/// Official PubGrub spec Example 3: Conflict resolution & backtracking across multiple levels.
test "pubgrub spec: conflict resolution with backtracking" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [("foo", @ranges.Range::higher_than(1))])
  reg.add_version("foo", 2, [("bar", @ranges.Range::between(1, 2))])
  reg.add_version("foo", 1, [])
  reg.add_version("bar", 1, [("foo", @ranges.Range::between(1, 2))])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, stats) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      assert_eq(sol.get("root"), Some(1))
      assert_eq(sol.get("foo"), Some(1))
      assert_eq(sol.get("bar"), None)
      assert_true(stats.conflicts >= 1)
    }
    NoSolution(_) => fail("expected valid solution foo=1")
  }
}

///|
/// Official PubGrub spec Example 4: Diamond unsolvable conflict.
test "pubgrub spec: unsolvable diamond conflict" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [
    ("foo", @ranges.Range::singleton(1)),
    ("bar", @ranges.Range::singleton(1)),
  ])
  reg.add_version("foo", 1, [("baz", @ranges.Range::between(1, 2))])
  reg.add_version("bar", 1, [("baz", @ranges.Range::between(2, 3))])
  reg.add_version("baz", 1, [])
  reg.add_version("baz", 2, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(_, _) => fail("expected NoSolution")
    NoSolution(failure) => {
      assert_eq(failure.root, "root")
      assert_eq(failure.root_version, 1)
      assert_true(failure.stats.conflicts >= 1)
    }
  }
}

///|
/// Circular dependency between two packages that IS satisfiable.
test "satisfiable cyclic dependency graph" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [("a", @ranges.Range::higher_than(1))])
  reg.add_version("a", 2, [("b", @ranges.Range::singleton(2))])
  reg.add_version("a", 1, [("b", @ranges.Range::singleton(1))])
  reg.add_version("b", 2, [("a", @ranges.Range::singleton(1))]) // breaks a=2
  reg.add_version("b", 1, [("a", @ranges.Range::singleton(1))]) // cycle with a=1!

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, _) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      assert_eq(sol.get("a"), Some(1))
      assert_eq(sol.get("b"), Some(1))
    }
    NoSolution(_) => fail("expected cycle (a=1, b=1) to succeed")
  }
}

///|
/// SelectionPolicy::Lowest implements Minimal Version Selection (MVS).
test "minimal version selection policy picks lowest compatible versions" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new(
    policy=Lowest,
  )
  reg.add_version("root", 1, [("lib", @ranges.Range::between(2, 5))])
  reg.add_version("lib", 1, [])
  reg.add_version("lib", 2, [])
  reg.add_version("lib", 3, [])
  reg.add_version("lib", 4, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, _) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      assert_eq(sol.get("lib"), Some(2))
    }
    NoSolution(_) => fail("expected lib=2")
  }
}

///|
/// Yanked / unavailable versions are cleanly skipped during solving.
test "unavailable yanked version falls back to older version" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [("tls", @ranges.Range::between(1, 4))])
  reg.add_version("tls", 1, [])
  reg.add_version("tls", 2, [])
  reg.mark_unavailable("tls", 3, "yanked due to CVE-2026-0001")

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(sol, _) => {
      assert_eq(@solver.verify_solution(provider, "root", 1, sol), Ok(()))
      assert_eq(sol.get("tls"), Some(2))
    }
    NoSolution(_) => fail("expected tls=2")
  }
}
