///|
test "parse_version and SemVer 2.0.0 precedence order" {
  // Official SemVer 2.0.0 §11.4.4 precedence chain
  let chain = [
    "1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2",
    "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0",
  ]
  let versions : Array[@semver.Version] = []
  for s in chain {
    let v = @semver.parse_version(s)
    assert_eq(v.to_string(), s)
    versions.push(v)
  }
  for i = 0; i < versions.length(); i = i + 1 {
    for j = i + 1; j < versions.length(); j = j + 1 {
      assert_true(versions[i].compare(versions[j]) < 0)
      assert_true(versions[j].compare(versions[i]) > 0)
    }
  }
}

///|
test "build metadata is preserved in Show but ignored in precedence" {
  let a = @semver.parse_version("1.2.3+build.1")
  let b = @semver.parse_version("1.2.3+build.2")
  assert_eq(a.to_string(), "1.2.3+build.1")
  assert_eq(a.compare(b), 0)
  assert_eq(a, b)
}

///|
test "invalid semver strings are rejected" {
  let bad = ["", "1", "1.2", "01.2.3", "1.2.3-", "1.2.3+", "1.2.3-01", "a.b.c"]
  for s in bad {
    let failed = try {
      ignore(@semver.parse_version(s))
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}

///|
test "caret and tilde requirements" {
  let caret1 = @semver.parse_req("^1.2.3")
  assert_true(caret1.contains(@semver.parse_version("1.2.3")))
  assert_true(caret1.contains(@semver.parse_version("1.9.9")))
  assert_false(caret1.contains(@semver.parse_version("1.2.2")))
  assert_false(caret1.contains(@semver.parse_version("2.0.0-alpha.1")))
  assert_false(caret1.contains(@semver.parse_version("2.0.0")))

  // ^0.2.3 allows [0.2.3, 0.3.0-0)
  let caret0 = @semver.parse_req("^0.2.3")
  assert_true(caret0.contains(@semver.parse_version("0.2.3")))
  assert_true(caret0.contains(@semver.parse_version("0.2.9")))
  assert_false(caret0.contains(@semver.parse_version("0.3.0-alpha")))
  assert_false(caret0.contains(@semver.parse_version("0.3.0")))

  // ^0.0.3 allows only [0.0.3, 0.0.4-0)
  let caret00 = @semver.parse_req("^0.0.3")
  assert_true(caret00.contains(@semver.parse_version("0.0.3")))
  assert_false(caret00.contains(@semver.parse_version("0.0.4")))

  // ~1.2.3 allows [1.2.3, 1.3.0-0)
  let tilde = @semver.parse_req("~1.2.3")
  assert_true(tilde.contains(@semver.parse_version("1.2.3")))
  assert_true(tilde.contains(@semver.parse_version("1.2.99")))
  assert_false(tilde.contains(@semver.parse_version("1.3.0")))
}

///|
test "compound intersections, unions, wildcards, and exclusions" {
  let r = @semver.parse_req(">=1.0.0, <2.0.0, !=1.5.0 || ^3.1.0")
  assert_true(r.contains(@semver.parse_version("1.0.0")))
  assert_true(r.contains(@semver.parse_version("1.4.9")))
  assert_false(r.contains(@semver.parse_version("1.5.0")))
  assert_true(r.contains(@semver.parse_version("1.5.1")))
  assert_false(r.contains(@semver.parse_version("2.0.0")))
  assert_false(r.contains(@semver.parse_version("3.0.9")))
  assert_true(r.contains(@semver.parse_version("3.1.0")))
  assert_true(r.contains(@semver.parse_version("3.9.0")))
  assert_false(r.contains(@semver.parse_version("4.0.0")))

  let wild = @semver.parse_req("1.2.*")
  assert_true(wild.contains(@semver.parse_version("1.2.0")))
  assert_true(wild.contains(@semver.parse_version("1.2.42")))
  assert_false(wild.contains(@semver.parse_version("1.3.0")))

  let spaced = @semver.parse_req(">= 1.0.0 < 1.5.0")
  assert_true(spaced.contains(@semver.parse_version("1.2.0")))
  assert_false(spaced.contains(@semver.parse_version("1.5.0")))
}
