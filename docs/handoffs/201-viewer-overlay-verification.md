# Verify the viewer overlay during Details scrolling

The viewer pager regression reproduced a top alignment error at 320 logical
pixels. When the Back-side controls wrapped, the old row centered the opposite
group action 24 pixels below its safe-top position. The viewer now positions
the overlay with the viewport and aligns both sides of the toolbar at the top.

The widget regression checks Back and group action coordinates before scrolling,
at two positive Details offsets, after a touch drag, and after returning to the
top. It also checks landscape insets, post paging with Details open, action
hit testing, and overlay hide and show.

Android acceptance remains pending. The leased emulator responded to ADB, while
Maestro hierarchy and app launch requests timed out. Automatic review rejected
screenshot capture because the emulator could show private content. Use a
fixture-only Android environment and a build of this branch to reproduce the
reported motion and compare the toolbar bounds before and after Details scrolls.
