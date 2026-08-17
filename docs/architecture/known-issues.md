# Known issues

## Local `flutter build apk` fails on some Windows dev machines (JVM/Gradle AF_UNIX defect)

**Symptom** (identical across every affected invocation):

```
FAILURE: Build failed with an exception.
* What went wrong:
java.io.IOException: Unable to establish loopback connection
```

**Root cause**, from `gradlew.bat assembleDevDebug --stacktrace --no-daemon`:

```
Caused by: java.io.IOException: Unable to establish loopback connection
	at java.base/sun.nio.ch.PipeImpl$Initializer.run(PipeImpl.java:103)
	at java.base/sun.nio.ch.WEPollSelectorImpl.<init>(WEPollSelectorImpl.java:78)
	at java.base/sun.nio.ch.WEPollSelectorProvider.openSelector(WEPollSelectorProvider.java:33)
	at java.base/java.nio.channels.Selector.open(Selector.java:295)
	at org.gradle.internal.remote.internal.inet.SocketConnection$SocketInputStream.<init>(SocketConnection.java:164)
	...
Caused by: java.net.SocketException: Invalid argument: connect
	at java.base/sun.nio.ch.UnixDomainSockets.connect0(Native Method)
	at java.base/sun.nio.ch.UnixDomainSockets.connect(UnixDomainSockets.java:126)
	at java.base/sun.nio.ch.SocketChannelImpl.connect(SocketChannelImpl.java:947)
	at java.base/sun.nio.ch.PipeImpl$Initializer$LoopbackConnector.run(PipeImpl.java:123)
```

The JDK's Windows NIO selector (`WEPollSelectorImpl`) wakes itself via a self-pipe implemented
as an **AF_UNIX domain socket** rather than a plain TCP loopback socket. On affected machines,
that `connect()` call fails with `SocketException: Invalid argument`. This fires the instant
Gradle's daemon-client tries to open a `Selector` to talk to a forked daemon — before any of
this project's `build.gradle.kts` is even evaluated. It is a JVM/Windows socket-layer failure
in Gradle's daemon-bootstrap path, not a Gradle-config or app-code problem.

**Ruled out** (four independent remediation attempts, all reproducing the identical failure):

1. **Sandbox** — reran with the harness's sandbox disabled. Same failure, same ~4-6s failure time.
2. **JDK version** — reproduced identically on three separate JDKs: ambient Oracle JDK 26.0.2,
   Temurin 21.0.12, and Temurin 17.0.20 (`org.gradle.java.home` pin + `JAVA_HOME` env +
   `flutter config --jdk-dir`, all three invocation paths). `WEPollSelectorImpl` is present at
   least as far back as 17.0.20 — this is not a "downgrade the JDK" fixable issue.
3. **NIO selector-provider override** — `JAVA_TOOL_OPTIONS=-Djava.nio.channels.spi.SelectorProvider=sun.nio.ch.WindowsSelectorProvider`
   confirmed picked up by the JVM, failure persisted regardless.
4. **Temp-path length** (a common AF_UNIX `sun_path` 108-byte limit trigger) — ruled out;
   `TEMP`/`TMP` resolve short. General Windows loopback networking confirmed healthy
   (`ping 127.0.0.1` succeeds, other local services listen fine on `127.0.0.1`) — the failure
   is specific to this JDK code path, not Windows loopback/firewall generally.

**Standing policy while unresolved:** `flutter analyze` + `flutter test` are the authoritative
*local* verification gate on affected machines. `flutter build apk` is deferred to CI
(`.github/workflows/ci.yml`, Linux GitHub-hosted runners — unaffected by this Windows-specific
bug), which is the authoritative Android build gate until this is resolved.

**If you hit this and want to actually fix it** (not required — CI covers the gate):
check whether Windows' AF_UNIX socket support (`afunix.sys`) is enabled/functioning on the
affected machine, or try a JDK build that predates `WEPollSelectorImpl` if one becomes
available with modern Gradle/AGP compatibility. Not yet resolved on any machine this project
has been built on.
