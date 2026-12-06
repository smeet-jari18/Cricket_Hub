/// Which build is this?
///
/// Bumped by hand whenever a fix that a tester is expected to *see* on the
/// phone goes in. Debug builds print it at startup and show it at the bottom of
/// the Menu screen, so "still not working" can be answered in two seconds:
///
///   * stamp visible and current  -> the phone really runs this code, so the
///     bug is still open;
///   * stamp missing or old       -> the phone runs an older build; the fix was
///     never installed.
///
/// Release builds stay clean: no stamp on screen, only in the log.
///
/// Keep the format short — it sits under the tagline.
const String kBuildStamp = 'fix-5 · 2026-10-18 · over-strip v2';

/// Human-readable line used by the debug footer and the startup log.
const String kBuildStampLine = 'build $kBuildStamp';
