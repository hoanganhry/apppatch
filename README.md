# worse_query

### A sandbox escape for iOS 26.0 - 26.7.2 / 27.2, with a system information console on top.

This is a proof-of-concept for developers and isn't useful by itself.

worse_query is the direct successor to [bad_query](https://github.com/forcequitOS/bad_query) and essentially replaces it. To use worse_query, you'll have to set up an App Group container for your app.

worse_query can access these paths:

```
/var/containers/Data/System (iOS 27)
/var/containers/Shared/SystemGroup/* (iOS 27)
/var/mobile/Containers/Data/Application/*
/var/mobile/Containers/Data/InternalDaemon/*
/var/mobile/Containers/Data/PluginKitPlugin/*
/var/mobile/Containers/Shared/AppGroup/*
/var/mobile/Containers/Shared/AppGroup (iOS 27)
```

<sub>**This is not relevant to a jailbreak and never will be.** Please don't mislead people into believing otherwise.</sub>

---

## Screenshots

| Overview | System information |
| --- | --- |
| ![overview](docs/overview.png) | ![system](docs/system-info.png) |

| Container scan | Escape console |
| --- | --- |
| ![containers](docs/containers.png) | ![sandbox](docs/sandbox.png) |

---

## 2.0 — what changed

The escape engine (`worse_query.m`, `pathleak.m`) is unchanged in behaviour, but everything around it
was rebuilt so the PoC can actually show what it reaches:

**Overview / system information**

* Device identity: name, model, `hw.model` identifier, iOS version, build, Darwin kernel, architecture.
* SoC and memory: core counts, cputype/subtype/cpufamily, caches, page size, physical memory, process footprint.
* Storage: volume capacity, free space, filesystem type, sandbox paths.
* Power and thermal: battery level/state, Low Power Mode, thermal state.
* Display, region/locale, network interfaces (IPv4/IPv6), process environment.
* Code-signing entitlements parsed from the embedded provisioning profile (App Groups, `get-task-allow`, team ID, expiry).
* Security posture: common jailbreak artifacts, `DYLD_*` injection variables, sandbox writability.

**Container inventory**

* Scans all six container roots with two strategies:
  1. **directory extension first** — one extension on the root, then direct child enumeration;
  2. **inode enumeration fallback** — `pathleak_scan` brute-forces inodes (now with a progress callback,
     live hit streaming and cancellation).
* Records: bundle/group identifier (`com.apple.containermanager.identifier`), MCM content class,
  on-disk footprint, item count, modification date, preference domains.

**File browser**

* A browsing session takes a single extension on the container root and keeps it while you drill down.
* File preview: text, `plist` (formatted tree), JSON, images and a hex dump for binaries.
* Full `lstat` metadata, POSIX mode, symlink destination and extended attributes, with copy actions.

**Escape console**

* Per-container-root reachability probes (all six documented paths).
* Manual target entry, flags mode (`standard` / `alternate` for iOS 26 App Group containers / `auto`),
  handle registry with individual and bulk release.
* Structured log with level filters, stdout capture and export, plus a JSON report of everything
  (system information + containers + scan summary + probes) via the share sheet.

## Project layout

```
worse_query/
  Core/
    AppConfig.swift        App Group identifier, version, OS helpers
    SandboxEscape.swift    typed wrapper: error mapping, token registry, probes
    ContainerScanner.swift container classes, scanning, AsyncStream progress events
    ContainerStore.swift   main-actor scan state
    FileBrowser.swift      listing, metadata, previews
    LogConsole.swift       in-app log + stdout capture
    SystemInfo.swift       system information collector
    Report.swift           JSON export
    Formatters.swift       byte/date/duration formatting
    AppModel.swift         shared root model
  Views/                   SwiftUI screens (dashboard, system, containers, sandbox, logs)
  worse_query.m            the escape engine
  pathleak.m               inode → path enumeration (+ progress/cancel callback)
```

## Building

Open `worse_query.xcodeproj`, set your team, and make sure the App Group in
`worse_query/worse_query.entitlements` matches the identifier used in the app
(default: `group.cc.forcequit.worse-query`). Container access fails with
“无法访问 App Group” when the group is not provisioned.

Debug launch arguments (DEBUG builds only): `-startTab system|containers|sandbox|logs`,
`-autoScan`, `-autoProbe`.

## How it works, briefly

1. `dlopen` `libsystem_containermanager`, build a class-7 (App Group) container query.
2. The query's part resolves to `Library/Caches` inside the working container, which is replaced with a
   symlink pointing at the target path.
3. `containermanagerd` resolves the symlink and the kernel issues a sandbox extension for the target.
4. Consuming the extension grants access to that container — a directory extension covers the whole subtree.
