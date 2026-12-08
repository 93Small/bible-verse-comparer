# Xcode Security Settings

Security build-setting decisions for SwiftVerseComparer.

## Enabled settings

- `ENABLE_ENHANCED_SECURITY`: Enabled on the VerseComparer target. Move this to the project level so future targets inherit it.
- `ENABLE_POINTER_AUTHENTICATION`: Enabled through Enhanced Security.
- `com.apple.security.hardened-process`: Enabled with Enhanced Security version 2.
- `com.apple.security.hardened-process.hardened-heap`: Enabled for allocator type isolation.
- `com.apple.security.hardened-process.dyld-ro`: Enabled to protect dyld state.
- `com.apple.security.hardened-process.platform-restrictions-string` to `2`: Enabled for runtime restrictions.
- `com.apple.security.hardened-process.checked-allocations`: Enabled in soft mode for hardware memory-tagging diagnostics on supported Macs.

## Disabled settings

- `ENABLE_APP_SANDBOX`: Explicitly disabled. The current Anki exporter launches `/usr/bin/zip`; replace it with an in-process archive implementation before sandbox adoption.
- `ENABLE_HARDENED_RUNTIME`: Disabled. Enable and validate this for distributed builds.

## Deferred

- Project-level `ENABLE_ENHANCED_SECURITY`: The protection currently evaluates to `YES`, but remains a target-level override. Move it to the project level and remove the target override.
- App Sandbox: Deferred until Anki ZIP creation no longer launches an external executable.
- Import resource limits: Add maximum JSON file count, individual and aggregate byte limits, verse count, and verse-text length to resist local resource exhaustion.
- Additional diagnostic settings: Deferred because the project is pure Swift and the offered checks primarily target C-family code.
