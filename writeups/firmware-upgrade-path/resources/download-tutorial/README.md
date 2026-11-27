# Download tutorial: offline validation

Operational helpers live together in [the tutorial](../../../../tutorials/download-firmware-without-installing/README.md). This directory contains development tests and fixtures only. No test connects to a router or Nokia, runs an installer, writes flash or changes configuration.

- `python3 scripts/test-ota-firmware-download.py`: 16 existing synthetic/mocked-HTTPS tests, including the compatibility entry point at the old script location.
- `python3 writeups/firmware-upgrade-path/resources/download-tutorial/test-files.py`: 9 tests for bounded package extraction, malformed directories, no-overwrite behavior, profile creation, missing key18 and complete raw-key decoding.
- `test-native.py`: builds against each supplied original runtime, mocks configuration/RI/key collection, and separately uses the original crypto library with explicit synthetic keys to encrypt/decrypt nonbootable data. It tests lengths around AES and 1024-byte boundaries, refuses overwrites and checks a fixed wrong-key failure removes the partial output.

Run the native suite under Linux/WSL:

```sh
python3 writeups/firmware-upgrade-path/resources/download-tutorial/test-native.py \
  --roots /private/path/roots.json \
  --out /private/path/native-results.json
```

The input is a private JSON object mapping arbitrary labels to extracted roots. Paths are deliberately absent from the published [result](native-results.json). It needs the same cross compiler, matching original libraries and QEMU as the tutorial. `native-fixture.c` supplies synthetic getters only; `native-encrypt-fixture.inc` is inserted into a temporary test build and is absent from the operational helper.

The supported runtime checks cover G6 IJL.J03/HJL.L91, Beacon 9 JJM.K44 and XS-2426X-A JJL.K67/KJL.K50. They establish compatible loading, exact synthetic crypto recovery and getter/output handling, not live cfgmgr correctness or genuine encrypted-offer recovery. Existing owner live credential/key observations retain their separate scope. The mandatory package SHA-256 check remains necessary: valid padding alone cannot authenticate a key or payload.

The initial boundary-test fixture briefly introduced a host compiler dependency on `GLIBC_2.38` through `atoi`; it failed before running on the original G6 runtime. Replacing that test-only parser with a small decimal parser removed the dependency. The operational helper did not use `atoi`.

The ACS staging recorder adds `test-capture.py`: three offline tests for Telnet negotiation and exact streaming of a growing file after unlink. Its remote commands are executed only in a local shell fixture. A separate owner-router transport probe read `/etc/buildinfo` only; no remote file was created. The stock G6 needs the OpenSSL base64 fallback and integer sleeps. This validates a small read-only transfer, not throughput during an ACS upgrade or whole-package preservation. See the tutorial's ACS section for the limits.

`test-url-watch.py` tests the actual native URL matcher under the original G6 runtime using synthetic `example.invalid` strings; see `url-watch-fixture-results.json`. It does not inspect a real process. Separately, a task-owned `/tmp` observer was armed on the owner's G6: read-only process-memory access and copying its JSONL baseline to private workstation storage were verified. That establishes observation/transport, not an ACS download or direct function-call interception. Original captured URLs and executable artifacts remain ignored/private.

The long observation mode is covered by `test-stream-strace.py`: it checks safe remote physical-line lengths and runs a fake tracer through the real remote control script, verifying deadline termination leaves a disposable target alive. These host-only tests do not ptrace anything. They caught an embedded-NUL string-escaping bug before the final deployed recorder. The two-hour controller streams directly to PC; raw-file readers now retry within the window and preserve separate attempt files with live progress metadata. Earlier short-window/SIGINT claims are superseded by the current tutorial and knowledgebase correction.

The initial `/dev/stdout` output assumption failed on the live embedded layout: it was a regular file, so an attachment/header alone did not prove streaming. The canonical recorder now uses `/proc/self/fd/1`. A live `/bin/true` trace emitted real `openat` records over that descriptor, and actual ACS-client syscall records were then verified in the corrected private PC log. The previous regular-file trace was preserved privately. This supplements the fake-tracer lifecycle tests, which do not themselves open the `-o` argument and therefore did not detect the layout issue.
