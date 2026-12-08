///|
/// A single SemVer 2.0.0 pre-release identifier.
/// Per SemVer 2.0.0 §11.4, numeric identifiers always have lower precedence
/// than non-numeric identifiers, numeric identifiers compare numerically,
/// and alphanumeric identifiers compare lexically in ASCII sort order.
#derive(Eq, Hash, Debug)
pub(all) enum PreIdent {
  Numeric(Int32)
  AlphaNum(String)
}

///|
fn compare_ascii_lex(a : String, b : String) -> Int32 {
  let len_a = a.length()
  let len_b = b.length()
  let min_len = if len_a < len_b { len_a } else { len_b }
  for i = 0; i < min_len; i = i + 1 {
    let ca = a.unsafe_get(i)
    let cb = b.unsafe_get(i)
    if ca != cb {
      return ca.compare(cb)
    }
  }
  len_a.compare(len_b)
}

///|
pub impl Compare for PreIdent with fn compare(self, other) {
  match (self, other) {
    (Numeric(a), Numeric(b)) => a.compare(b)
    (Numeric(_), AlphaNum(_)) => -1
    (AlphaNum(_), Numeric(_)) => 1
    (AlphaNum(a), AlphaNum(b)) => compare_ascii_lex(a, b)
  }
}

///|
pub impl Show for PreIdent with fn output(self, logger) {
  match self {
    Numeric(n) => logger.write_string(n.to_string())
    AlphaNum(s) => logger.write_string(s)
  }
}

///|
/// A Semantic Version following SemVer 2.0.0 (`MAJOR.MINOR.PATCH[-PRE][+BUILD]`).
///
/// Equality and ordering follow SemVer 2.0.0 §10-11: build metadata is ignored
/// for version precedence so `Compare` and `Eq` remain mutually consistent
/// inside `Range[Version]`.
#derive(Debug)
pub struct Version {
  major : Int32
  minor : Int32
  patch : Int32
  pre : Array[PreIdent]
  build : Array[String]
}

///|
/// Create a release version `major.minor.patch` with no pre-release or build metadata.
pub fn Version::new(major : Int32, minor : Int32, patch : Int32) -> Version {
  { major, minor, patch, pre: [], build: [], }
}

///|
/// Create a version with optional pre-release and build metadata.
pub fn Version::with_meta(
  major : Int32,
  minor : Int32,
  patch : Int32,
  pre~ : Array[PreIdent] = [],
  build~ : Array[String] = [],
) -> Version {
  { major, minor, patch, pre, build, }
}

///|
/// Return the smallest possible pre-release version for `(major, minor, patch)`,
/// namely `major.minor.patch-0`. Useful as an exclusive upper bound that also
/// excludes pre-releases of the target release.
pub fn Version::lowest_pre(
  major : Int32,
  minor : Int32,
  patch : Int32,
) -> Version {
  { major, minor, patch, pre: [Numeric(0)], build: [], }
}

///|
/// Return `true` iff this version carries pre-release identifiers.
pub fn Version::is_prerelease(self : Version) -> Bool {
  !self.pre.is_empty()
}

///|
/// Return a copy of this version with build metadata stripped.
pub fn Version::without_build(self : Version) -> Version {
  {
    major: self.major,
    minor: self.minor,
    patch: self.patch,
    pre: self.pre.copy(),
    build: [],
  }
}

///|
pub impl Compare for Version with fn compare(self, other) {
  let c1 = self.major.compare(other.major)
  if c1 != 0 {
    return c1
  }
  let c2 = self.minor.compare(other.minor)
  if c2 != 0 {
    return c2
  }
  let c3 = self.patch.compare(other.patch)
  if c3 != 0 {
    return c3
  }
  match (self.pre.is_empty(), other.pre.is_empty()) {
    (true, true) => 0
    // A normal release has higher precedence than a pre-release version.
    (true, false) => 1
    (false, true) => -1
    (false, false) => {
      let min_len = if self.pre.length() < other.pre.length() {
        self.pre.length()
      } else {
        other.pre.length()
      }
      for i = 0; i < min_len; i = i + 1 {
        let c = Compare::compare(self.pre[i], other.pre[i])
        if c != 0 {
          return c
        }
      }
      self.pre.length().compare(other.pre.length())
    }
  }
}

///|
/// Compare two versions using SemVer 2.0.0 precedence rules.
pub fn Version::compare(self : Version, other : Version) -> Int32 {
  Compare::compare(self, other)
}

///|
pub impl Eq for Version with fn equal(self, other) {
  Compare::compare(self, other) == 0
}

///|
pub impl Hash for Version with fn hash_combine(self, hasher) {
  hasher.combine_int(self.major)
  hasher.combine_int(self.minor)
  hasher.combine_int(self.patch)
  for ident in self.pre {
    Hash::hash_combine(ident, hasher)
  }
}

///|
pub impl Show for Version with fn output(self, logger) {
  logger.write_string(self.major.to_string())
  logger.write_char('.')
  logger.write_string(self.minor.to_string())
  logger.write_char('.')
  logger.write_string(self.patch.to_string())
  if !self.pre.is_empty() {
    logger.write_char('-')
    for i = 0; i < self.pre.length(); i = i + 1 {
      if i > 0 {
        logger.write_char('.')
      }
      Show::output(self.pre[i], logger)
    }
  }
  if !self.build.is_empty() {
    logger.write_char('+')
    for i = 0; i < self.build.length(); i = i + 1 {
      if i > 0 {
        logger.write_char('.')
      }
      logger.write_string(self.build[i])
    }
  }
}

///|
/// Format this version as a standard SemVer string.
pub fn Version::to_string(self : Version) -> String {
  Show::to_string(self)
}

///|
/// Errors produced while parsing a SemVer version or version requirement string.
#derive(Eq, Debug)
pub(all) suberror SemverError {
  InvalidVersion(String)
  InvalidRequirement(String)
}

///|
pub impl Show for SemverError with fn output(self, logger) {
  match self {
    InvalidVersion(msg) => logger.write_string("invalid version: " + msg)
    InvalidRequirement(msg) =>
      logger.write_string("invalid requirement: " + msg)
  }
}

///|
fn is_ascii_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_ident_char(c : Char) -> Bool {
  (c >= '0' && c <= '9') ||
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  c == '-'
}

///|
/// Parse a non-negative integer without leading zeros (unless `"0"`).
fn parse_semver_uint(s : String) -> Int32? {
  if s.is_empty() {
    return None
  }
  let chars = s.to_array()
  if chars.length() > 1 && chars[0] == '0' {
    return None
  }
  let mut acc = 0
  for c in chars {
    if !is_ascii_digit(c) {
      return None
    }
    let digit = c.to_int() - '0'.to_int()
    if acc > (2147483647 - digit) / 10 {
      return None
    }
    acc = acc * 10 + digit
  }
  Some(acc)
}

///|
fn split_by_char(s : String, sep : Char) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in s {
    if c == sep {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn split_once(s : String, sep : Char) -> (String, String?) {
  let left = StringBuilder()
  let right = StringBuilder()
  let mut found = false
  for c in s {
    if !found && c == sep {
      found = true
    } else if !found {
      left.write_char(c)
    } else {
      right.write_char(c)
    }
  }
  if found {
    (left.to_string(), Some(right.to_string()))
  } else {
    (left.to_string(), None)
  }
}

///|
fn parse_pre_idents(raw : String) -> Array[PreIdent] raise SemverError {
  if raw.is_empty() {
    raise InvalidVersion("empty pre-release section")
  }
  let parts = split_by_char(raw, '.')
  let idents : Array[PreIdent] = []
  for part in parts {
    if part.is_empty() {
      raise InvalidVersion("empty pre-release identifier")
    }
    let mut all_digits = true
    for c in part {
      if !is_ident_char(c) {
        raise InvalidVersion("illegal character in pre-release: " + part)
      }
      if !is_ascii_digit(c) {
        all_digits = false
      }
    }
    if all_digits {
      match parse_semver_uint(part) {
        Some(n) => idents.push(Numeric(n))
        None => raise InvalidVersion("invalid numeric pre-release: " + part)
      }
    } else {
      idents.push(AlphaNum(part))
    }
  }
  idents
}

///|
fn parse_build_idents(raw : String) -> Array[String] raise SemverError {
  if raw.is_empty() {
    raise InvalidVersion("empty build metadata")
  }
  let parts = split_by_char(raw, '.')
  for part in parts {
    if part.is_empty() {
      raise InvalidVersion("empty build identifier")
    }
    for c in part {
      if !is_ident_char(c) {
        raise InvalidVersion("illegal character in build metadata: " + part)
      }
    }
  }
  parts
}

///|
/// Parse a strict SemVer 2.0.0 version string (e.g. `"1.2.3"`, `"2.0.0-rc.1+exp.sha"`).
/// An optional leading `'v'` or `'V'` is not accepted; strip it beforehand if desired.
pub fn parse_version(input : String) -> Version raise SemverError {
  let trimmed = input.trim().to_owned()
  if trimmed.is_empty() {
    raise InvalidVersion("empty string")
  }
  let (without_build, build_opt) = split_once(trimmed, '+')
  let (core_part, pre_opt) = split_once(without_build, '-')
  let nums = split_by_char(core_part, '.')
  if nums.length() != 3 {
    raise InvalidVersion("expected MAJOR.MINOR.PATCH in \"" + trimmed + "\"")
  }
  let major = match parse_semver_uint(nums[0]) {
    Some(n) => n
    None => raise InvalidVersion("invalid major version: " + nums[0])
  }
  let minor = match parse_semver_uint(nums[1]) {
    Some(n) => n
    None => raise InvalidVersion("invalid minor version: " + nums[1])
  }
  let patch = match parse_semver_uint(nums[2]) {
    Some(n) => n
    None => raise InvalidVersion("invalid patch version: " + nums[2])
  }
  let pre = match pre_opt {
    Some(raw) => parse_pre_idents(raw)
    None => []
  }
  let build = match build_opt {
    Some(raw) => parse_build_idents(raw)
    None => []
  }
  { major, minor, patch, pre, build, }
}
