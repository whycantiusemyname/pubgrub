///|
/// High-level ergonomic SemVer package registry backed by `@solver.OfflineProvider`.
///
/// Allows registering packages and constraints with standard SemVer strings
/// (`"1.2.3"`, `"^1.0.0"`, `"~2.1.0"`, `">=1.0.0, <2.0.0 || ^3.0.0"`, `"1.2.*"`)
/// and running the PubGrub CDCL solver in one call.
pub struct SemverRegistry {
  priv inner : @solver.OfflineProvider[String, @semver.Version]
}

///|
/// Create an empty `SemverRegistry` with the requested selection policy (`Highest` by default).
pub fn SemverRegistry::new(
  policy~ : @solver.SelectionPolicy = Highest,
) -> SemverRegistry {
  { inner: @solver.OfflineProvider::new(policy~), }
}

///|
/// Change the version selection policy (`Highest` or `Lowest`).
pub fn SemverRegistry::set_policy(
  self : SemverRegistry,
  policy : @solver.SelectionPolicy,
) -> Unit {
  self.inner.set_policy(policy)
}

///|
/// Register package `pkg` at SemVer string `version` with string dependency
/// constraints `(dep_pkg, req_expr)`.
pub fn SemverRegistry::add(
  self : SemverRegistry,
  pkg : String,
  version : String,
  deps : Array[(String, String)],
) -> Unit raise @semver.SemverError {
  let parsed_ver = @semver.parse_version(version)
  let parsed_deps : Array[(String, @ranges.Range[@semver.Version])] = Array(
    capacity=deps.length(),
  )
  for dep in deps {
    let (dep_pkg, req_str) = dep
    let range = @semver.parse_req(req_str)
    parsed_deps.push((dep_pkg, range))
  }
  self.inner.add_version(pkg, parsed_ver, parsed_deps)
}

///|
/// Mark a package version as yanked / unavailable with a human-readable reason.
pub fn SemverRegistry::yank(
  self : SemverRegistry,
  pkg : String,
  version : String,
  reason : String,
) -> Unit raise @semver.SemverError {
  let parsed_ver = @semver.parse_version(version)
  self.inner.mark_unavailable(pkg, parsed_ver, reason)
}

///|
/// Resolve dependencies for `(root, root_version)` using PubGrub CDCL.
pub fn SemverRegistry::resolve(
  self : SemverRegistry,
  root : String,
  root_version : String,
) -> @solver.SolveResult[String, @semver.Version] raise @semver.SemverError {
  let parsed_ver = @semver.parse_version(root_version)
  @solver.resolve(self.inner.to_provider(), root, parsed_ver)
}

///|
/// Independently verify that `solution` satisfies every constraint from `(root, root_version)`.
pub fn SemverRegistry::verify(
  self : SemverRegistry,
  root : String,
  root_version : String,
  solution : Map[String, @semver.Version],
) -> Result[Unit, String] raise @semver.SemverError {
  let parsed_ver = @semver.parse_version(root_version)
  @solver.verify_solution(self.inner.to_provider(), root, parsed_ver, solution)
}

///|
/// Export a resolved dependency graph as a Mermaid `flowchart LR`.
pub fn SemverRegistry::render_solution_mermaid(
  self : SemverRegistry,
  solution : Map[String, @semver.Version],
) -> String {
  @solver.render_solution_mermaid(self.inner.to_provider(), solution)
}

///|
/// Format a PubGrub conflict failure into human-readable prose with numbered
/// derivation line references.
pub fn format_conflict_report(
  failure : @solver.SolveFailure[String, @semver.Version],
) -> String {
  @solver.format_report(failure)
}

///|
/// Export a PubGrub conflict derivation DAG as a Mermaid `flowchart TD`.
pub fn render_conflict_mermaid(
  failure : @solver.SolveFailure[String, @semver.Version],
) -> String {
  @solver.render_conflict_mermaid(failure)
}

///|
fn compare_lex(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let m = if la < lb { la } else { lb }
  for i = 0; i < m; i = i + 1 {
    let ca = a.unsafe_get(i)
    let cb = b.unsafe_get(i)
    if ca != cb {
      return ca.compare(cb)
    }
  }
  la.compare(lb)
}

///|
/// Format a resolved solution map as a deterministic sorted lockfile summary.
pub fn format_lockfile(solution : Map[String, @semver.Version]) -> String {
  let names : Array[String] = []
  for pkg, _ in solution {
    names.push(pkg)
  }
  names.sort_by(compare_lex)
  let buf = StringBuilder()
  for i = 0; i < names.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('\n')
    }
    let pkg = names[i]
    match solution.get(pkg) {
      Some(ver) => {
        buf.write_string(pkg)
        buf.write_string(" = \"")
        buf.write_string(ver.to_string())
        buf.write_char('"')
      }
      None => ()
    }
  }
  buf.to_string()
}
