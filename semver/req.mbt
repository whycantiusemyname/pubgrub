///|
/// Partial version parsed inside a constraint expression (`1`, `1.2`, `1.2.3-alpha`, `1.x`).
priv struct PartialVersion {
  major : Int32
  minor : Int32?
  patch : Int32?
  pre : Array[PreIdent]
}

///|
fn is_wildcard_token(s : String) -> Bool {
  s == "*" || s == "x" || s == "X"
}

///|
fn parse_partial(raw : String) -> PartialVersion? raise SemverError {
  let s = raw.trim().to_owned()
  if s.is_empty() {
    raise InvalidRequirement("empty version operand")
  }
  if is_wildcard_token(s) {
    return None
  }
  let (without_build, build_opt) = split_once(s, '+')
  match build_opt {
    Some(b) => ignore(parse_build_idents(b))
    None => ()
  }
  let (core_part, pre_opt) = split_once(without_build, '-')
  let parts = split_by_char(core_part, '.')
  if parts.length() < 1 || parts.length() > 3 {
    raise InvalidRequirement("invalid version operand: " + s)
  }
  if is_wildcard_token(parts[0]) {
    return None
  }
  let major = match parse_semver_uint(parts[0]) {
    Some(n) => n
    None => raise InvalidRequirement("invalid major version: " + parts[0])
  }
  let minor : Int32? = if parts.length() >= 2 && !is_wildcard_token(parts[1]) {
    match parse_semver_uint(parts[1]) {
      Some(n) => Some(n)
      None => raise InvalidRequirement("invalid minor version: " + parts[1])
    }
  } else {
    None
  }
  let patch : Int32? = if parts.length() == 3 && !is_wildcard_token(parts[2]) {
    if minor is None {
      raise InvalidRequirement("patch cannot follow wildcard minor: " + s)
    }
    match parse_semver_uint(parts[2]) {
      Some(n) => Some(n)
      None => raise InvalidRequirement("invalid patch version: " + parts[2])
    }
  } else {
    None
  }
  let pre = match pre_opt {
    Some(p) => {
      if patch is None {
        raise InvalidRequirement(
          "pre-release requires full MAJOR.MINOR.PATCH: " + s,
        )
      }
      parse_pre_idents(p)
    }
    None => []
  }
  Some({ major, minor, patch, pre, })
}

///|
fn partial_lower_version(p : PartialVersion) -> Version {
  {
    major: p.major,
    minor: p.minor.unwrap_or(0),
    patch: p.patch.unwrap_or(0),
    pre: p.pre,
    build: [],
  }
}

///|
/// Compile a caret requirement (`^...`) into a `Range[Version]`.
fn compile_caret(p_opt : PartialVersion?) -> @ranges.Range[Version] {
  match p_opt {
    None => @ranges.Range::full()
    Some(p) => {
      let lo = partial_lower_version(p)
      let hi = match (p.major, p.minor, p.patch) {
        (0, None, _) => Version::lowest_pre(1, 0, 0)
        (0, Some(0), None) => Version::lowest_pre(0, 1, 0)
        (0, Some(0), Some(patch)) => Version::lowest_pre(0, 0, patch + 1)
        (0, Some(minor), _) => Version::lowest_pre(0, minor + 1, 0)
        (major, _, _) => Version::lowest_pre(major + 1, 0, 0)
      }
      @ranges.Range::between(lo, hi)
    }
  }
}

///|
/// Compile a tilde requirement (`~...`) into a `Range[Version]`.
fn compile_tilde(p_opt : PartialVersion?) -> @ranges.Range[Version] {
  match p_opt {
    None => @ranges.Range::full()
    Some(p) => {
      let lo = partial_lower_version(p)
      let hi = match p.minor {
        None => Version::lowest_pre(p.major + 1, 0, 0)
        Some(minor) => Version::lowest_pre(p.major, minor + 1, 0)
      }
      @ranges.Range::between(lo, hi)
    }
  }
}

///|
/// Compile an equality/wildcard requirement (`=1.2.3`, `1.2.*`, `1.2`, `1`).
fn compile_exact_or_wildcard(p_opt : PartialVersion?) -> @ranges.Range[Version] {
  match p_opt {
    None => @ranges.Range::full()
    Some(p) =>
      match (p.minor, p.patch) {
        (None, _) =>
          @ranges.Range::between(
            Version::new(p.major, 0, 0),
            Version::lowest_pre(p.major + 1, 0, 0),
          )
        (Some(minor), None) =>
          @ranges.Range::between(
            Version::new(p.major, minor, 0),
            Version::lowest_pre(p.major, minor + 1, 0),
          )
        (Some(minor), Some(patch)) =>
          @ranges.Range::singleton(
            Version::with_meta(p.major, minor, patch, pre=p.pre),
          )
      }
  }
}

///|
/// Compile a single comparator atom such as `^1.2.3`, `>=1.0`, `<2.0.0`, `!=1.5.0`, `1.2.*`.
fn compile_atom(raw : String) -> @ranges.Range[Version] raise SemverError {
  let s = raw.trim().to_owned()
  if s.is_empty() {
    raise InvalidRequirement("empty comparator")
  }
  if is_wildcard_token(s) {
    return @ranges.Range::full()
  }
  if s.has_prefix(">=") {
    let rest = s[2:].to_owned()
    match parse_partial(rest) {
      None => @ranges.Range::full()
      Some(p) => @ranges.Range::higher_than(partial_lower_version(p))
    }
  } else if s.has_prefix("<=") {
    let rest = s[2:].to_owned()
    match parse_partial(rest) {
      None => @ranges.Range::full()
      Some(p) =>
        match (p.minor, p.patch) {
          (None, _) =>
            @ranges.Range::strictly_lower_than(
              Version::lowest_pre(p.major + 1, 0, 0),
            )
          (Some(minor), None) =>
            @ranges.Range::strictly_lower_than(
              Version::lowest_pre(p.major, minor + 1, 0),
            )
          (Some(_), Some(_)) =>
            @ranges.Range::lower_than(partial_lower_version(p))
        }
    }
  } else if s.has_prefix("!=") {
    let rest = s[2:].to_owned()
    compile_exact_or_wildcard(parse_partial(rest)).complement()
  } else if s.has_prefix("==") {
    let rest = s[2:].to_owned()
    compile_exact_or_wildcard(parse_partial(rest))
  } else if s.has_prefix(">") {
    let rest = s[1:].to_owned()
    match parse_partial(rest) {
      None => @ranges.Range::empty()
      Some(p) =>
        match (p.minor, p.patch) {
          (None, _) =>
            @ranges.Range::higher_than(Version::new(p.major + 1, 0, 0))
          (Some(minor), None) =>
            @ranges.Range::higher_than(Version::new(p.major, minor + 1, 0))
          (Some(_), Some(_)) =>
            @ranges.Range::strictly_higher_than(partial_lower_version(p))
        }
    }
  } else if s.has_prefix("<") {
    let rest = s[1:].to_owned()
    match parse_partial(rest) {
      None => @ranges.Range::empty()
      Some(p) =>
        match (p.minor, p.patch) {
          (None, _) =>
            @ranges.Range::strictly_lower_than(
              Version::lowest_pre(p.major, 0, 0),
            )
          (Some(minor), None) =>
            @ranges.Range::strictly_lower_than(
              Version::lowest_pre(p.major, minor, 0),
            )
          (Some(_), Some(_)) =>
            @ranges.Range::strictly_lower_than(partial_lower_version(p))
        }
    }
  } else if s.has_prefix("^") {
    let rest = s[1:].to_owned()
    compile_caret(parse_partial(rest))
  } else if s.has_prefix("~") {
    let rest = s[1:].to_owned()
    compile_tilde(parse_partial(rest))
  } else if s.has_prefix("=") {
    let rest = s[1:].to_owned()
    compile_exact_or_wildcard(parse_partial(rest))
  } else {
    compile_exact_or_wildcard(parse_partial(s))
  }
}

///|
/// Split `input` on `||` union separators.
fn split_or_clauses(input : String) -> Array[String] {
  let chars = input.to_array()
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '|' && i + 1 < chars.length() && chars[i + 1] == '|' {
      out.push(buf.to_string())
      buf.reset()
      i += 2
    } else {
      buf.write_char(chars[i])
      i += 1
    }
  }
  out.push(buf.to_string())
  out
}

///|
/// Tokenize a single AND clause into comparator atoms, allowing both `,` and
/// whitespace as separators, and attaching space-separated operators like `>= 1.0.0`.
fn tokenize_and_clause(clause : String) -> Array[String] {
  let raw_tokens : Array[String] = []
  let buf = StringBuilder()
  for c in clause {
    if c == ',' || c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      let tok = buf.to_string()
      if !tok.is_empty() {
        raw_tokens.push(tok)
        buf.reset()
      }
    } else {
      buf.write_char(c)
    }
  }
  let tail = buf.to_string()
  if !tail.is_empty() {
    raw_tokens.push(tail)
  }
  // Merge standalone operator tokens (`>=`, `<=`, `!=`, `==`, `>`, `<`, `=`, `^`, `~`) with next token.
  let merged : Array[String] = []
  let mut i = 0
  while i < raw_tokens.length() {
    let tok = raw_tokens[i]
    let is_bare_op = tok == ">=" ||
      tok == "<=" ||
      tok == "!=" ||
      tok == "==" ||
      tok == ">" ||
      tok == "<" ||
      tok == "=" ||
      tok == "^" ||
      tok == "~"
    if is_bare_op && i + 1 < raw_tokens.length() {
      merged.push(tok + raw_tokens[i + 1])
      i += 2
    } else {
      merged.push(tok)
      i += 1
    }
  }
  merged
}

///|
/// Parse a Cargo/npm/MoonBit-style SemVer requirement expression into a
/// canonical `Range[Version]`.
///
/// Supported syntax:
/// - Exact & wildcards: `1.2.3`, `=1.2.3`, `1.2.*`, `1.*`, `*`
/// - Caret & tilde: `^1.2.3`, `^0.2.3`, `^0.0.3`, `~1.2.3`
/// - Comparators: `>=1.0.0`, `<2.0.0`, `>1.0.0`, `<=2.0.0`, `!=1.5.0`
/// - Conjunction (comma or space): `>=1.0.0, <2.0.0`, `>=1.0.0 <2.0.0 !=1.4.0`
/// - Disjunction (`||`): `^1.2.0 || ^2.0.0`
pub fn parse_req(input : String) -> @ranges.Range[Version] raise SemverError {
  let trimmed = input.trim().to_owned()
  if trimmed.is_empty() {
    raise InvalidRequirement("empty requirement string")
  }
  let clauses = split_or_clauses(trimmed)
  let mut result : @ranges.Range[Version] = @ranges.Range::empty()
  for clause in clauses {
    let tokens = tokenize_and_clause(clause)
    if tokens.is_empty() {
      raise InvalidRequirement("empty clause in \"" + trimmed + "\"")
    }
    let mut clause_range : @ranges.Range[Version] = @ranges.Range::full()
    for tok in tokens {
      let atom = compile_atom(tok)
      clause_range = clause_range.intersection(atom)
    }
    result = result.union(clause_range)
  }
  result
}
