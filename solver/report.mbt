///|
/// Leaf node of a conflict derivation tree representing an external fact from
/// the package registry or root request.
#derive(Debug)
pub(all) enum ExternalCause[P, V] {
  FromRoot(P, V)
  NoVersions(P, @ranges.Range[V])
  FromDependency(P, @ranges.Range[V], P, @ranges.Range[V])
  Unavailable(P, @ranges.Range[V], String)
}

///|
/// Internal node of a conflict derivation tree derived by resolving `cause1`
/// and `cause2`.
#derive(Debug)
pub struct DerivedNode[P, V] {
  incompat_id : Int32
  terms : Map[P, Term[V]]
  shared_ref_count : Int32
  cause1 : DerivationTree[P, V]
  cause2 : DerivationTree[P, V]
}

///|
/// Structured proof tree explaining why no valid version assignment exists.
#derive(Debug)
pub(all) enum DerivationTree[P, V] {
  External(ExternalCause[P, V])
  Derived(DerivedNode[P, V])
}

///|
/// Count how many times each incompatibility ID appears in the derivation DAG
/// rooted at `root_id`.
fn[P, V] count_refs(
  store : Array[Incompatibility[P, V]],
  id : Int32,
  counts : Map[Int32, Int32],
) -> Unit {
  let prev = counts.get_or_default(id, 0)
  counts[id] = prev + 1
  if prev > 0 {
    return
  }
  match store[id].cause {
    FromConflictResolution(id1, id2) => {
      count_refs(store, id1, counts)
      count_refs(store, id2, counts)
    }
    _ => ()
  }
}

///|
fn[P, V] build_tree_rec(
  store : Array[Incompatibility[P, V]],
  id : Int32,
  counts : Map[Int32, Int32],
) -> DerivationTree[P, V] {
  let inc = store[id]
  match inc.cause {
    FromRoot(p, v) => External(FromRoot(p, v))
    NoVersions(p, r) => External(NoVersions(p, r))
    FromDependency(p, r1, dep, r2) => External(FromDependency(p, r1, dep, r2))
    Unavailable(p, r, reason) => External(Unavailable(p, r, reason))
    FromConflictResolution(id1, id2) =>
      Derived({
        incompat_id: id,
        terms: inc.terms,
        shared_ref_count: counts.get_or_default(id, 1),
        cause1: build_tree_rec(store, id1, counts),
        cause2: build_tree_rec(store, id2, counts),
      })
  }
}

///|
/// Materialize the full `DerivationTree[P, V]` from a `SolveFailure`.
pub fn[P, V] SolveFailure::derivation_tree(
  self : SolveFailure[P, V],
) -> DerivationTree[P, V] {
  let counts : Map[Int32, Int32] = Map([])
  count_refs(self.incompatibilities, self.root_incompat_id, counts)
  build_tree_rec(self.incompatibilities, self.root_incompat_id, counts)
}

///|
fn[P : Show, V : Show + Eq] describe_pkg_range(
  pkg : P,
  range : @ranges.Range[V],
) -> String {
  if range.is_full() {
    "any version of " + Show::to_string(pkg)
  } else {
    Show::to_string(pkg) + " " + range.to_string()
  }
}

///|
/// Format an external incompatibility as an English clause (without trailing period).
fn[P : Show, V : Show + Eq] format_external_clause(
  cause : ExternalCause[P, V],
) -> String {
  match cause {
    FromRoot(p, v) =>
      "the root package is " + Show::to_string(p) + " " + Show::to_string(v)
    NoVersions(p, r) =>
      if r.is_full() {
        "there are no available versions of " + Show::to_string(p)
      } else {
        "no versions of " + Show::to_string(p) + " match " + r.to_string()
      }
    FromDependency(p, r1, dep, r2) =>
      if r2.is_empty() {
        describe_pkg_range(p, r1) +
        " has an impossible dependency on " +
        Show::to_string(dep)
      } else {
        describe_pkg_range(p, r1) + " depends on " + describe_pkg_range(dep, r2)
      }
    Unavailable(p, r, reason) =>
      describe_pkg_range(p, r) + " is unavailable (" + reason + ")"
  }
}

///|
/// Format a derived incompatibility's terms as an English conclusion statement.
fn[P : Eq + Show, V : Compare + Eq + Show] format_derived_conclusion(
  terms : Map[P, Term[V]],
  root : P,
  root_ver : V,
) -> String {
  if terms.is_empty() {
    return "version solving failed"
  }
  if terms.length() == 1 {
    for pkg, term in terms {
      if pkg == root {
        match term {
          Positive(r) =>
            if r.contains(root_ver) {
              return "version solving failed"
            }
          Negative(_) => ()
        }
      }
      match term {
        Positive(r) => return describe_pkg_range(pkg, r) + " is forbidden"
        Negative(r) => return describe_pkg_range(pkg, r) + " must be selected"
      }
    }
  }
  if terms.length() == 2 {
    let entries : Array[(P, Term[V])] = []
    for pkg, term in terms {
      entries.push((pkg, term))
    }
    let (p1, t1) = entries[0]
    let (p2, t2) = entries[1]
    match (t1, t2) {
      (Positive(r1), Negative(r2)) =>
        return describe_pkg_range(p1, r1) +
          " requires " +
          describe_pkg_range(p2, r2)
      (Negative(r1), Positive(r2)) =>
        return describe_pkg_range(p2, r2) +
          " requires " +
          describe_pkg_range(p1, r1)
      (Positive(r1), Positive(r2)) =>
        return describe_pkg_range(p1, r1) +
          " is incompatible with " +
          describe_pkg_range(p2, r2)
      (Negative(r1), Negative(r2)) =>
        return "either " +
          describe_pkg_range(p1, r1) +
          " or " +
          describe_pkg_range(p2, r2) +
          " must be selected"
    }
  }
  // General fallback for >= 3 terms
  let buf = StringBuilder()
  let mut first = true
  for pkg, term in terms {
    if !first {
      buf.write_string(" and ")
    }
    first = false
    buf.write_string(Show::to_string(pkg))
    buf.write_char(' ')
    buf.write_string(term.to_string())
  }
  buf.write_string(" are mutually incompatible")
  buf.to_string()
}

///|
priv struct ReportWriter[P, V] {
  root : P
  root_ver : V
  lines : Array[(String, Int32?)]
  line_numbers : Map[Int32, Int32]
  mut next_num : Int32
}

///|
fn[P, V] ReportWriter::new(root : P, root_ver : V) -> ReportWriter[P, V] {
  { root, root_ver, lines: [], line_numbers: Map([]), next_num: 1, }
}

///|
fn[P, V] ReportWriter::write_line(
  self : ReportWriter[P, V],
  text : String,
  incompat_id : Int32?,
  needs_number : Bool,
) -> Unit {
  if needs_number {
    let num = self.next_num
    self.next_num += 1
    match incompat_id {
      Some(id) => self.line_numbers[id] = num
      None => ()
    }
    self.lines.push((text, Some(num)))
  } else {
    self.lines.push((text, None))
  }
}

///|
fn[P : Eq + Show, V : Compare + Eq + Show] ReportWriter::explain(
  self : ReportWriter[P, V],
  tree : DerivationTree[P, V],
  is_root : Bool,
) -> Unit {
  match tree {
    External(ext) => {
      let text = "Because " +
        format_external_clause(ext) +
        ", version solving failed."
      self.write_line(text, None, false)
    }
    Derived(node) => {
      // If already printed with a line number, nothing to re-emit here.
      if self.line_numbers.contains(node.incompat_id) {
        return
      }
      let need_num = !is_root && node.shared_ref_count > 1
      let conclusion = format_derived_conclusion(
        node.terms,
        self.root,
        self.root_ver,
      )
      match (node.cause1, node.cause2) {
        (External(e1), External(e2)) => {
          let text = "Because " +
            format_external_clause(e1) +
            " and " +
            format_external_clause(e2) +
            ", " +
            conclusion +
            "."
          self.write_line(text, Some(node.incompat_id), need_num)
        }
        (Derived(d1), External(e2)) =>
          match self.line_numbers.get(d1.incompat_id) {
            Some(num1) => {
              let text = "Because " +
                format_derived_conclusion(d1.terms, self.root, self.root_ver) +
                " (" +
                num1.to_string() +
                ") and " +
                format_external_clause(e2) +
                ", " +
                conclusion +
                "."
              self.write_line(text, Some(node.incompat_id), need_num)
            }
            None => {
              self.explain(Derived(d1), false)
              let ref_suffix = match self.line_numbers.get(d1.incompat_id) {
                Some(n) => " (" + n.to_string() + ")"
                None => ""
              }
              let text = "And because " +
                format_external_clause(e2) +
                ref_suffix +
                ", " +
                conclusion +
                "."
              self.write_line(text, Some(node.incompat_id), need_num)
            }
          }
        (External(e1), Derived(d2)) =>
          match self.line_numbers.get(d2.incompat_id) {
            Some(num2) => {
              let text = "Because " +
                format_external_clause(e1) +
                " and " +
                format_derived_conclusion(d2.terms, self.root, self.root_ver) +
                " (" +
                num2.to_string() +
                "), " +
                conclusion +
                "."
              self.write_line(text, Some(node.incompat_id), need_num)
            }
            None => {
              self.explain(Derived(d2), false)
              let ref_suffix = match self.line_numbers.get(d2.incompat_id) {
                Some(n) => " (" + n.to_string() + ")"
                None => ""
              }
              let text = "And because " +
                format_external_clause(e1) +
                ref_suffix +
                ", " +
                conclusion +
                "."
              self.write_line(text, Some(node.incompat_id), need_num)
            }
          }
        (Derived(d1), Derived(d2)) => {
          // Branching proof: assign line numbers to both sub-derivations if not yet numbered.
          if !self.line_numbers.contains(d1.incompat_id) {
            self.explain_numbered(d1)
          }
          let n1 = self.line_numbers.get_or_default(d1.incompat_id, 0)
          self.lines.push(("", None))
          if !self.line_numbers.contains(d2.incompat_id) {
            self.explain_numbered(d2)
          }
          let n2 = self.line_numbers.get_or_default(d2.incompat_id, 0)
          let c1 = format_derived_conclusion(d1.terms, self.root, self.root_ver)
          let c2 = format_derived_conclusion(d2.terms, self.root, self.root_ver)
          let text = "Thus, because " +
            c1 +
            " (" +
            n1.to_string() +
            ") and " +
            c2 +
            " (" +
            n2.to_string() +
            "), " +
            conclusion +
            "."
          self.write_line(text, Some(node.incompat_id), need_num)
        }
      }
    }
  }
}

///|
fn[P : Eq + Show, V : Compare + Eq + Show] ReportWriter::explain_numbered(
  self : ReportWriter[P, V],
  node : DerivedNode[P, V],
) -> Unit {
  if self.line_numbers.contains(node.incompat_id) {
    return
  }
  let forced = {
    incompat_id: node.incompat_id,
    terms: node.terms,
    shared_ref_count: if node.shared_ref_count < 2 {
      2
    } else {
      node.shared_ref_count
    },
    cause1: node.cause1,
    cause2: node.cause2,
  }
  self.explain(Derived(forced), false)
}

///|
/// Render a human-readable PubGrub conflict explanation with numbered line
/// references for branching and shared derivations.
pub fn[P : Eq + Show, V : Compare + Eq + Show] format_report(
  failure : SolveFailure[P, V],
) -> String {
  let tree = failure.derivation_tree()
  let writer = ReportWriter::new(failure.root, failure.root_version)
  writer.explain(tree, true)
  let buf = StringBuilder()
  for i = 0; i < writer.lines.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('\n')
    }
    let (line, num_opt) = writer.lines[i]
    match num_opt {
      Some(n) => {
        buf.write_string("(")
        buf.write_string(n.to_string())
        buf.write_string(") ")
        buf.write_string(line)
      }
      None => buf.write_string(line)
    }
  }
  buf.to_string()
}

///|
fn escape_mermaid_label(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    if c == '"' {
      buf.write_char('\'')
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Export the CDCL conflict derivation DAG of `failure` as a Mermaid `flowchart TD`.
pub fn[P : Eq + Show, V : Compare + Eq + Show] render_conflict_mermaid(
  failure : SolveFailure[P, V],
) -> String {
  let buf = StringBuilder()
  buf.write_string("flowchart TD\n")
  let visited : Map[Int32, Bool] = Map([])
  let queue : Array[Int32] = [failure.root_incompat_id]
  visited[failure.root_incompat_id] = true
  let mut head = 0
  while head < queue.length() {
    let id = queue[head]
    head += 1
    let inc = failure.incompatibilities[id]
    let node_id = "I" + id.to_string()
    match inc.cause {
      FromConflictResolution(id1, id2) => {
        let label = escape_mermaid_label(
          format_derived_conclusion(
            inc.terms,
            failure.root,
            failure.root_version,
          ),
        )
        if id == failure.root_incompat_id {
          buf.write_string("  " + node_id + "[[\"" + label + "\"]]\n")
        } else {
          buf.write_string("  " + node_id + "(\"" + label + "\")\n")
        }
        buf.write_string("  I" + id1.to_string() + " --> " + node_id + "\n")
        buf.write_string("  I" + id2.to_string() + " --> " + node_id + "\n")
        if !visited.contains(id1) {
          visited[id1] = true
          queue.push(id1)
        }
        if !visited.contains(id2) {
          visited[id2] = true
          queue.push(id2)
        }
      }
      FromRoot(p, v) => {
        let label = escape_mermaid_label(format_external_clause(FromRoot(p, v)))
        buf.write_string("  " + node_id + "[\"" + label + "\"]\n")
      }
      NoVersions(p, r) => {
        let label = escape_mermaid_label(
          format_external_clause(NoVersions(p, r)),
        )
        buf.write_string("  " + node_id + "[\"" + label + "\"]\n")
      }
      FromDependency(p, r1, dep, r2) => {
        let label = escape_mermaid_label(
          format_external_clause(FromDependency(p, r1, dep, r2)),
        )
        buf.write_string("  " + node_id + "[\"" + label + "\"]\n")
      }
      Unavailable(p, r, reason) => {
        let label = escape_mermaid_label(
          format_external_clause(Unavailable(p, r, reason)),
        )
        buf.write_string("  " + node_id + "[\"" + label + "\"]\n")
      }
    }
  }
  buf.to_string()
}

///|
/// Export a resolved dependency solution as a Mermaid `flowchart LR`.
pub fn[P : Hash + Eq + Compare + Show, V : Eq + Show] render_solution_mermaid(
  provider : Provider[P, V],
  solution : Map[P, V],
) -> String {
  let pkgs : Array[P] = []
  for pkg, _ in solution {
    pkgs.push(pkg)
  }
  pkgs.sort_by(fn(a, b) { Compare::compare(a, b) })
  let ids : Map[P, String] = Map([])
  let buf = StringBuilder()
  buf.write_string("flowchart LR\n")
  for i = 0; i < pkgs.length(); i = i + 1 {
    let pkg = pkgs[i]
    let nid = "P" + i.to_string()
    ids[pkg] = nid
    match solution.get(pkg) {
      Some(ver) => {
        let label = escape_mermaid_label(
          Show::to_string(pkg) + "@" + Show::to_string(ver),
        )
        buf.write_string("  " + nid + "[\"" + label + "\"]\n")
      }
      None => ()
    }
  }
  for pkg in pkgs {
    match (ids.get(pkg), solution.get(pkg)) {
      (Some(src_id), Some(ver)) =>
        match (provider.get_dependencies)(pkg, ver) {
          Available(deps) =>
            for dep in deps {
              let (dep_pkg, dep_range) = dep
              match ids.get(dep_pkg) {
                Some(dst_id) => {
                  let edge = escape_mermaid_label(dep_range.to_string())
                  buf.write_string(
                    "  " + src_id + " -->|\"" + edge + "\"| " + dst_id + "\n",
                  )
                }
                None => ()
              }
            }
          Unavailable(_) => ()
        }
      _ => ()
    }
  }
  buf.to_string()
}
