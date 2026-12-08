///|
test "linear conflict report explains missing transitive version clearly" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("app", 1, [("http", @ranges.Range::singleton(2))])
  reg.add_version("http", 2, [("tls", @ranges.Range::between(3, 5))])
  reg.add_version("tls", 1, [])
  reg.add_version("tls", 2, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "app", 1) {
    Solved(_, _) => fail("expected NoSolution")
    NoSolution(failure) => {
      let report = @solver.format_report(failure)
      assert_true(report.contains("app 1"))
      assert_true(report.contains("http 2"))
      assert_true(report.contains("tls"))
      assert_true(report.contains("version solving failed"))

      let mermaid = @solver.render_conflict_mermaid(failure)
      assert_true(mermaid.has_prefix("flowchart TD"))
      assert_true(mermaid.contains("-->"))
    }
  }
}

///|
test "diamond conflict report explains both conflicting branches" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("root", 1, [
    ("foo", @ranges.Range::singleton(1)),
    ("bar", @ranges.Range::singleton(1)),
  ])
  reg.add_version("foo", 1, [("shared", @ranges.Range::between(1, 2))])
  reg.add_version("bar", 1, [("shared", @ranges.Range::between(2, 3))])
  reg.add_version("shared", 1, [])
  reg.add_version("shared", 2, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "root", 1) {
    Solved(_, _) => fail("expected NoSolution")
    NoSolution(failure) => {
      let report = @solver.format_report(failure)
      assert_true(report.contains("foo 1"))
      assert_true(report.contains("bar 1"))
      assert_true(report.contains("shared"))
      assert_true(report.contains("version solving failed"))
    }
  }
}

///|
test "solution mermaid diagram renders selected nodes and constraint edges" {
  let reg : @solver.OfflineProvider[String, Int32] = @solver.OfflineProvider::new()
  reg.add_version("app", 1, [("core", @ranges.Range::higher_than(1))])
  reg.add_version("core", 2, [])

  let provider = reg.to_provider()
  match @solver.resolve(provider, "app", 1) {
    NoSolution(_) => fail("expected solution")
    Solved(sol, _) => {
      let diagram = @solver.render_solution_mermaid(provider, sol)
      assert_true(diagram.has_prefix("flowchart LR"))
      assert_true(diagram.contains("app@1"))
      assert_true(diagram.contains("core@2"))
      assert_true(diagram.contains(">=1"))
    }
  }
}
