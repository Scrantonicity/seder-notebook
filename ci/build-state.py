#!/usr/bin/env python3
"""Waits until App Store Connect has processed an uploaded build, and says where it stands.

An upload that succeeded is not yet a build that can be installed: Apple processes it first,
and can refuse it then. This asks App Store Connect until the build is ready or refused.

Usage: build-state.py <bundle id> <build number>
Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (the .p8 file). Prints no secret.
Exit: 0 ready to install, 1 refused, 2 not known when the time was up.
"""
import base64, json, os, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
MINUTES = 30


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def raw_signature(der: bytes) -> bytes:
    """An ECDSA signature as a token carries it: r and s, 32 bytes each, out of openssl's DER."""
    at, parts = 2, []
    for _ in range(2):
        length = der[at + 1]
        parts.append(der[at + 2:at + 2 + length].lstrip(b"\0").rjust(32, b"\0"))
        at += 2 + length
    return b"".join(parts)


def token() -> str:
    now = int(time.time())
    head = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    body = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
    text = ".".join(b64(json.dumps(part).encode()) for part in (head, body))
    signed = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["ASC_KEY_PATH"]],
                            input=text.encode(), capture_output=True, check=True).stdout
    return f"{text}.{b64(raw_signature(signed))}"


def ask(path: str, **query: str) -> dict:
    request = urllib.request.Request(f"{API}/{path}?{urllib.parse.urlencode(query)}",
                                     headers={"Authorization": f"Bearer {token()}"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def main() -> int:
    bundle, number = sys.argv[1:3]
    until = time.time() + MINUTES * 60
    app, said = None, None
    while time.time() < until:
        try:
            app = app or ask("apps", **{"filter[bundleId]": bundle})["data"][0]["id"]
            builds = ask("builds", **{"filter[app]": app, "filter[version]": number, "sort": "-uploadedDate",
                                      "include": "buildBetaDetail", "limit": "1"})
            state, testers = "NOT LISTED YET", ""
            if builds["data"]:
                state = builds["data"][0]["attributes"]["processingState"]
                testers = next((i["attributes"].get("internalBuildState", "") for i in builds.get("included", [])), "")
            if (state, testers) != said:
                said = (state, testers)
                print(time.strftime("%H:%M:%S"), f"build {number}: {state}", f"· internal testing: {testers}" if testers else "", flush=True)
            if state in ("FAILED", "INVALID"):
                return 1
            if state == "VALID" and testers in ("IN_BETA_TESTING", "READY_FOR_BETA_TESTING"):
                return 0
        except (urllib.error.URLError, TimeoutError, IndexError) as error:
            print(time.strftime("%H:%M:%S"), "asked and got no answer:", error, flush=True)
        time.sleep(30)
    return 2


def check() -> None:
    """`build-state.py --check`: the signature's two shapes, short and padded numbers included."""
    r, s = b"\x80" + b"\1" * 31, b"\7" * 31
    der = b"\x30\x44" + b"\x02\x21\0" + r + b"\x02\x1f" + s
    assert raw_signature(der) == r + b"\0" + s
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
    else:
        sys.exit(main())
