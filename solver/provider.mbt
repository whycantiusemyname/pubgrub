///|
/// Dependency lookup result for a concrete package version `(pkg, ver)`.
#derive(Debug)
pub(all) enum Dependencies[P, V] {
  /// Package version is available and requires each `(dep_pkg, allowed_range)`.
  Available(Array[(P, @ranges.Range[V])])
  /// Package version cannot be selected (e.g. yanked or incompatible platform).
  Unavailable(String)
}

///|
/// Strategy used by `OfflineProvider` when picking among eligible versions.
#derive(Eq, Debug)
pub(all) enum SelectionPolicy {
  /// Pick the highest compatible version (default in Cargo, uv, pub).
  Highest
  /// Pick the lowest compatible version (minimal version selection).
  Lowest
}

///|
/// Generic dependency provider interface consumed by the PubGrub solver.
///
/// Decouples the CDCL solver core from any particular registry format,
/// network layer, or version representation `V`.
pub struct Provider[P, V] {
  /// Priority heuristic for choosing the next undecided package.
  /// Higher values are selected first (e.g. `-matching_version_count` so
  /// 0-candidate packages trigger immediate conflict learning).
  prioritize : (P, @ranges.Range[V]) -> Int32
  /// Pick a single candidate version of `pkg` belonging to `range`, or `None`
  /// if no available version satisfies `range`.
  choose_version : (P, @ranges.Range[V]) -> V?
  /// Return the dependencies (or unavailability reason) of `(pkg, ver)`.
  get_dependencies : (P, V) -> Dependencies[P, V]
}

///|
/// Construct a custom `Provider[P, V]` from three callback functions.
pub fn[P, V] Provider::new(
  prioritize~ : (P, @ranges.Range[V]) -> Int32,
  choose_version~ : (P, @ranges.Range[V]) -> V?,
  get_dependencies~ : (P, V) -> Dependencies[P, V],
) -> Provider[P, V] {
  { prioritize, choose_version, get_dependencies, }
}

///|
/// In-memory package registry implementing `Provider[P, V]` for arbitrary
/// package identifiers `P` and totally ordered versions `V`.
pub struct OfflineProvider[P, V] {
  priv packages : Map[P, Array[(V, Dependencies[P, V])]]
  priv mut policy : SelectionPolicy
}

///|
/// Create an empty `OfflineProvider` with the given selection policy (default `Highest`).
pub fn[P : Hash + Eq, V] OfflineProvider::new(
  policy~ : SelectionPolicy = Highest,
) -> OfflineProvider[P, V] {
  { packages: Map([]), policy, }
}

///|
/// Change the version selection policy (`Highest` or `Lowest`).
pub fn[P, V] OfflineProvider::set_policy(
  self : OfflineProvider[P, V],
  policy : SelectionPolicy,
) -> Unit {
  self.policy = policy
}

///|
/// Register package version `(pkg, ver)` with the given list of dependencies.
/// If `(pkg, ver)` was already registered, its entry is replaced.
pub fn[P : Hash + Eq, V : Compare + Eq] OfflineProvider::add_version(
  self : OfflineProvider[P, V],
  pkg : P,
  ver : V,
  deps : Array[(P, @ranges.Range[V])],
) -> Unit {
  self.upsert_entry(pkg, ver, Available(deps))
}

///|
/// Register package version `(pkg, ver)` as unavailable (e.g. yanked) with a reason.
pub fn[P : Hash + Eq, V : Compare + Eq] OfflineProvider::mark_unavailable(
  self : OfflineProvider[P, V],
  pkg : P,
  ver : V,
  reason : String,
) -> Unit {
  self.upsert_entry(pkg, ver, Unavailable(reason))
}

///|
fn[P : Hash + Eq, V : Compare + Eq] OfflineProvider::upsert_entry(
  self : OfflineProvider[P, V],
  pkg : P,
  ver : V,
  entry : Dependencies[P, V],
) -> Unit {
  let versions = match self.packages.get(pkg) {
    Some(arr) => arr
    None => {
      let arr : Array[(V, Dependencies[P, V])] = []
      self.packages[pkg] = arr
      arr
    }
  }
  for i = 0; i < versions.length(); i = i + 1 {
    if versions[i].0 == ver {
      versions[i] = (ver, entry)
      return
    }
  }
  versions.push((ver, entry))
  versions.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
}

///|
/// Return all registered versions of `pkg` in ascending order.
pub fn[P : Hash + Eq, V] OfflineProvider::versions_of(
  self : OfflineProvider[P, V],
  pkg : P,
) -> Array[V] {
  match self.packages.get(pkg) {
    None => []
    Some(entries) => {
      let out : Array[V] = Array(capacity=entries.length())
      for entry in entries {
        out.push(entry.0)
      }
      out
    }
  }
}

///|
/// Look up the dependencies of `(pkg, ver)`.
pub fn[P : Hash + Eq, V : Eq] OfflineProvider::dependencies_of(
  self : OfflineProvider[P, V],
  pkg : P,
  ver : V,
) -> Dependencies[P, V] {
  match self.packages.get(pkg) {
    None => Unavailable("package not found in registry")
    Some(entries) => {
      for entry in entries {
        if entry.0 == ver {
          return entry.1
        }
      }
      Unavailable("version not found in registry")
    }
  }
}

///|
/// Count how many registered versions of `pkg` fall inside `range`.
pub fn[P : Hash + Eq, V : Compare] OfflineProvider::count_matching(
  self : OfflineProvider[P, V],
  pkg : P,
  range : @ranges.Range[V],
) -> Int32 {
  match self.packages.get(pkg) {
    None => 0
    Some(entries) => {
      let mut count = 0
      for entry in entries {
        if range.contains(entry.0) {
          count += 1
        }
      }
      count
    }
  }
}

///|
/// Choose the preferred version of `pkg` in `range` according to `self.policy`.
pub fn[P : Hash + Eq, V : Compare] OfflineProvider::choose_version(
  self : OfflineProvider[P, V],
  pkg : P,
  range : @ranges.Range[V],
) -> V? {
  match self.packages.get(pkg) {
    None => None
    Some(entries) =>
      match self.policy {
        Highest => {
          let mut i = entries.length() - 1
          while i >= 0 {
            if range.contains(entries[i].0) {
              return Some(entries[i].0)
            }
            i -= 1
          }
          None
        }
        Lowest => {
          for entry in entries {
            if range.contains(entry.0) {
              return Some(entry.0)
            }
          }
          None
        }
      }
  }
}

///|
/// Convert this `OfflineProvider` into a generic `Provider[P, V]`.
pub fn[P : Hash + Eq, V : Compare + Eq] OfflineProvider::to_provider(
  self : OfflineProvider[P, V],
) -> Provider[P, V] {
  Provider::new(
    prioritize=fn(pkg, range) { -self.count_matching(pkg, range) },
    choose_version=fn(pkg, range) { self.choose_version(pkg, range) },
    get_dependencies=fn(pkg, ver) { self.dependencies_of(pkg, ver) },
  )
}
