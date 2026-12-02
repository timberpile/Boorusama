# Clipboard exports with credentials

[Issue #196](https://github.com/timberpile/Boorusama/issues/196)

## Native verification

- A disposable Android API 37 instrumentation probe exercised the production
  clip builder. It verified exact text, both MIME types, and the sensitive
  flag on credential-bearing clips.
- The Windows runner passed an MSVC syntax check. The host denied access to
  a separate window station before the runtime probe reached the clipboard.
  On a disposable Windows desktop, verify exact plain-text paste and confirm
  that a credential-bearing export stays out of Windows Clipboard History and
  Cloud Clipboard.
- The Linux host has no Xcode. On iOS and macOS, verify that a confirmed
  credential-bearing export pastes on its source device and stays off a paired
  device through Universal Clipboard. Verify native export detection and plain
  text paste for a credential-free export as well.

Use synthetic export data for these checks.
