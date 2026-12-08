///|
test "end-to-end SemverRegistry resolves complex graph and skips yanked CVE" {
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("moon-web", "0.1.0", [
    ("http-core", "^1.2.0"),
    ("router", "^2.0.0"),
    ("json-codec", "^1.0.0"),
  ])
  reg.add("http-core", "1.2.0", [("tls-kit", "^1.0.0")])
  reg.add("http-core", "1.4.0", [("tls-kit", "^1.2.0")])
  reg.add("router", "2.0.0", [("http-core", "^1.0.0")])
  reg.add("router", "2.1.0", [("http-core", ">=1.3.0, <2.0.0")])
  reg.add("json-codec", "1.0.0", [])
  reg.add("json-codec", "1.5.2", [])
  reg.add("tls-kit", "1.2.0", [])
  reg.add("tls-kit", "1.2.4", [])
  reg.yank("tls-kit", "1.2.5", "yanked due to TLS handshake CVE")

  match reg.resolve("moon-web", "0.1.0") {
    Solved(sol, _stats) => {
      assert_eq(reg.verify("moon-web", "0.1.0", sol), Ok(()))
      assert_eq(sol.get("http-core"), Some(@semver.parse_version("1.4.0")))
      assert_eq(sol.get("router"), Some(@semver.parse_version("2.1.0")))
      assert_eq(sol.get("tls-kit"), Some(@semver.parse_version("1.2.4")))
      assert_eq(sol.get("json-codec"), Some(@semver.parse_version("1.5.2")))

      let lock = @pubgrub.format_lockfile(sol)
      assert_true(lock.contains("tls-kit = \"1.2.4\""))

      let mermaid = reg.render_solution_mermaid(sol)
      assert_true(mermaid.has_prefix("flowchart LR"))
      assert_true(mermaid.contains("moon-web@0.1.0"))
    }
    NoSolution(failure) =>
      fail("unexpected conflict:\n" + @pubgrub.format_conflict_report(failure))
  }
}

///|
test "end-to-end SemverRegistry reports diamond SemVer conflict clearly" {
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("app", "1.0.0", [("auth", "^1.0.0"), ("storage", "^2.0.0")])
  reg.add("auth", "1.0.0", [("crypto", "^1.0.0")])
  reg.add("storage", "2.0.0", [("crypto", "^2.0.0")])
  reg.add("crypto", "1.4.0", [])
  reg.add("crypto", "2.1.0", [])

  match reg.resolve("app", "1.0.0") {
    Solved(_, _) => fail("expected unsolvable diamond conflict")
    NoSolution(failure) => {
      let report = @pubgrub.format_conflict_report(failure)
      assert_true(report.contains("auth"))
      assert_true(report.contains("storage"))
      assert_true(report.contains("crypto"))
      assert_true(report.contains("version solving failed"))

      let mermaid = @pubgrub.render_conflict_mermaid(failure)
      assert_true(mermaid.has_prefix("flowchart TD"))
    }
  }
}

///|
test "end-to-end SemverRegistry Highest vs Lowest policy comparison" {
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("cli", "0.1.0", [("fmt", "^1.0.0")])
  reg.add("fmt", "1.0.0", [])
  reg.add("fmt", "1.3.0", [])
  reg.add("fmt", "1.9.2", [])

  match reg.resolve("cli", "0.1.0") {
    Solved(sol, _) =>
      assert_eq(sol.get("fmt"), Some(@semver.parse_version("1.9.2")))
    NoSolution(_) => fail("expected solution")
  }

  reg.set_policy(Lowest)
  match reg.resolve("cli", "0.1.0") {
    Solved(sol, _) =>
      assert_eq(sol.get("fmt"), Some(@semver.parse_version("1.0.0")))
    NoSolution(_) => fail("expected solution")
  }
}
