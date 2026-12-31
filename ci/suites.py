#!/usr/bin/env python3
"""The test suites of one part of all of them: `ci/suites.py 2/3` prints the second third, and
`ci/suites.py 2/3 --count` how many tests are in it. Each suite is in exactly one part, so the parts
together are the whole run."""
import glob
import re
import sys

part, parts = map(int, sys.argv[1].split("/"))
assert 1 <= part <= parts, "a part is 1/3, 2/3 or 3/3"
suites, tests = {}, 0
for file in sorted(glob.glob("Tests/*.swift")):
    suite = None
    tests += len(re.findall(r"@Test\b", open(file, encoding="utf-8").read()))
    for line in open(file, encoding="utf-8"):
        head = re.match(r"(?:@\w+(?:\([^)]*\))?\s+|nonisolated |final |private |fileprivate )*(?:struct|class|enum|actor|extension)\s+(\w+)", line)
        if head:
            suite = head[1]
        elif line.startswith("}"):
            suite = None
        if re.search(r"^\s*(@\w+ )*@Test\b", line):
            assert suite, f"{file}: a test outside a suite is in no part: {line.strip()}"
            suites[suite] = suites.get(suite, 0) + 1
assert tests == sum(suites.values()), f"{tests} tests are written and {sum(suites.values())} are in a part"
# The largest first, each to the part that has the fewest tests.
shares = [[0, []] for _ in range(parts)]
for suite in sorted(suites, key=lambda name: (-suites[name], name)):
    share = min(shares, key=lambda share: share[0])
    share[0] += suites[suite]
    share[1].append(suite)
print(shares[part - 1][0] if "--count" in sys.argv else " ".join(shares[part - 1][1]))
