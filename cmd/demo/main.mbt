///|
fn format_verify(res : Result[Unit, String]) -> String {
  match res {
    Ok(_) => "OK"
    Err(msg) => "FAILED (" + msg + ")"
  }
}

///|
fn print_banner(title : String) -> Unit {
  println("")
  println("==================================================================")
  println("  " + title)
  println("==================================================================")
}

///|
fn run_scenario_1() -> Unit raise @semver.SemverError {
  print_banner(
    "Scenario 1: MoonBit Web Service Resolution (SemVer + Yanked CVE)",
  )
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("moon-web", "0.1.0", [
    ("http-core", "^1.2.0"),
    ("router", "^2.0.0"),
    ("json-codec", "^1.0.0"),
    ("logger", "~0.4.0"),
  ])
  reg.add("http-core", "1.2.0", [("tls-kit", "^1.0.0")])
  reg.add("http-core", "1.4.2", [("tls-kit", "^1.2.0"), ("bytes-io", "^0.8.0")])
  reg.add("router", "2.0.0", [("http-core", "^1.0.0")])
  reg.add("router", "2.1.3", [("http-core", ">=1.3.0, <2.0.0")])
  reg.add("json-codec", "1.0.0", [])
  reg.add("json-codec", "1.6.0", [("bytes-io", "^0.8.0")])
  reg.add("logger", "0.4.0", [])
  reg.add("logger", "0.4.5", [])
  reg.add("bytes-io", "0.8.1", [])
  reg.add("bytes-io", "0.8.4", [])
  reg.add("tls-kit", "1.2.0", [])
  reg.add("tls-kit", "1.2.4", [])
  reg.yank("tls-kit", "1.2.5", "CVE-2026-0001 handshake vulnerability")

  match reg.resolve("moon-web", "0.1.0") {
    Solved(sol, stats) => {
      let verified = reg.verify("moon-web", "0.1.0", sol)
      println("Status  : SOLVED (verified=" + format_verify(verified) + ")")
      println(
        "Stats   : decisions=" +
        stats.decisions.to_string() +
        ", propagations=" +
        stats.propagations.to_string() +
        ", conflicts=" +
        stats.conflicts.to_string() +
        ", backtracks=" +
        stats.backtracks.to_string(),
      )
      println("\nLockfile:")
      println(@pubgrub.format_lockfile(sol))
      println("\nMermaid Dependency Graph:")
      println(reg.render_solution_mermaid(sol))
    }
    NoSolution(failure) => println(@pubgrub.format_conflict_report(failure))
  }
}

///|
fn run_scenario_2() -> Unit raise @semver.SemverError {
  print_banner(
    "Scenario 2: CDCL Conflict Learning & Non-Chronological Backtrack",
  )
  let reg = @pubgrub.SemverRegistry::new()
  // `orm` has fewer matching versions (3) than `pool` (4), so PubGrub tries
  // `orm@3.1.0` first, hits a conflict on `driver`, learns the incompatibility,
  // backtracks, and finds `orm@2.4.0` + `pool@2.3.0` + `driver@2.3.0`.
  reg.add("analytics-svc", "1.0.0", [
    ("orm", ">=2.0.0, <4.0.0"),
    ("pool", "^2.0.0"),
  ])
  reg.add("orm", "3.1.0", [("driver", "^3.0.0")])
  reg.add("orm", "3.0.0", [("driver", "^3.0.0")])
  reg.add("orm", "2.4.0", [("driver", "^2.1.0")])
  reg.add("pool", "2.3.0", [("driver", "^2.0.0")])
  reg.add("pool", "2.2.0", [("driver", "^2.0.0")])
  reg.add("pool", "2.1.0", [("driver", "^2.0.0")])
  reg.add("pool", "2.0.0", [("driver", "^2.0.0")])
  reg.add("driver", "3.0.0", [])
  reg.add("driver", "2.3.0", [])
  reg.add("driver", "2.1.0", [])

  match reg.resolve("analytics-svc", "1.0.0") {
    Solved(sol, stats) => {
      let verified = reg.verify("analytics-svc", "1.0.0", sol)
      println("Status  : SOLVED (verified=" + format_verify(verified) + ")")
      println(
        "Stats   : decisions=" +
        stats.decisions.to_string() +
        ", conflicts=" +
        stats.conflicts.to_string() +
        ", backtracks=" +
        stats.backtracks.to_string() +
        ", learned_incompats=" +
        stats.incompatibilities.to_string(),
      )
      println("\nLockfile:")
      println(@pubgrub.format_lockfile(sol))
    }
    NoSolution(failure) => println(@pubgrub.format_conflict_report(failure))
  }
}

///|
fn run_scenario_3() -> Unit raise @semver.SemverError {
  print_banner("Scenario 3: Highest-Version vs Minimal-Version Selection (MVS)")
  let reg = @pubgrub.SemverRegistry::new(
    policy=@solver.SelectionPolicy::Highest,
  )
  reg.add("sdk", "1.0.0", [("core", "^1.0.0"), ("serde", "^1.2.0")])
  reg.add("core", "1.0.0", [])
  reg.add("core", "1.5.0", [])
  reg.add("serde", "1.2.0", [("core", ">=1.0.0")])
  reg.add("serde", "1.4.0", [("core", ">=1.2.0")])

  println("[Policy: Highest]")
  match reg.resolve("sdk", "1.0.0") {
    Solved(sol, _) => println(@pubgrub.format_lockfile(sol))
    NoSolution(f) => println(@pubgrub.format_conflict_report(f))
  }

  reg.set_policy(@solver.SelectionPolicy::Lowest)
  println("\n[Policy: Lowest / Minimal Version Selection]")
  match reg.resolve("sdk", "1.0.0") {
    Solved(sol, _) => println(@pubgrub.format_lockfile(sol))
    NoSolution(f) => println(@pubgrub.format_conflict_report(f))
  }
}

///|
fn run_scenario_4() -> Unit raise @semver.SemverError {
  print_banner(
    "Scenario 4: Unsolvable Diamond Conflict -> Prose Report & Mermaid DAG",
  )
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("edge-gateway", "1.0.0", [
    ("auth-plugin", "^1.0.0"),
    ("metrics-plugin", "^2.0.0"),
  ])
  reg.add("auth-plugin", "1.2.0", [("crypto-core", "^1.0.0")])
  reg.add("metrics-plugin", "2.1.0", [("crypto-core", "^2.0.0")])
  reg.add("crypto-core", "1.8.0", [])
  reg.add("crypto-core", "2.2.0", [])

  match reg.resolve("edge-gateway", "1.0.0") {
    Solved(_, _) => println("Unexpectedly solved!")
    NoSolution(failure) => {
      println("Human-Readable PubGrub Explanation:")
      println(@pubgrub.format_conflict_report(failure))
      println("\nMermaid Conflict Derivation Tree:")
      println(@pubgrub.render_conflict_mermaid(failure))
    }
  }
}

///|
fn run_scenario_5() -> Unit raise @semver.SemverError {
  print_banner("Scenario 5: Satisfiable Circular Dependency Graph")
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("compiler", "0.1.0", [("ast", "^1.0.0")])
  reg.add("ast", "1.1.0", [("printer", "=1.1.0")])
  reg.add("ast", "1.0.0", [("printer", "=1.0.0")])
  reg.add("printer", "1.1.0", [("ast", "=1.0.0")]) // breaks ast@1.1.0!
  reg.add("printer", "1.0.0", [("ast", "=1.0.0")]) // consistent cycle!

  match reg.resolve("compiler", "0.1.0") {
    Solved(sol, stats) => {
      let verified = reg.verify("compiler", "0.1.0", sol)
      println("Status  : SOLVED (verified=" + format_verify(verified) + ")")
      println(
        "Stats   : decisions=" +
        stats.decisions.to_string() +
        ", conflicts=" +
        stats.conflicts.to_string() +
        ", backtracks=" +
        stats.backtracks.to_string(),
      )
      println("\nLockfile:")
      println(@pubgrub.format_lockfile(sol))
    }
    NoSolution(failure) => println(@pubgrub.format_conflict_report(failure))
  }
}

///|
fn main {
  try {
    run_scenario_1()
    run_scenario_2()
    run_scenario_3()
    run_scenario_4()
    run_scenario_5()
  } catch {
    err => println("Demo error: " + Show::to_string(err))
  }
}
