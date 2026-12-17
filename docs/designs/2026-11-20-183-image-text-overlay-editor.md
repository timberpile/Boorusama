# Simple Image Text Editor — #183

Status: **Approved for implementation.**
Issue: https://github.com/timberpile/Boorusama/issues/183
Depends on: #180.

## Goal and deliberately limited V1

Android Viewer offers **Remix** for media the appropriate editor supports.

- Still images and GIF files open a fitted canvas at their decoded orientation. The source remains bound to its Viewer profile and exact selected rendition. A pinch or drag begun on the background changes only the preview camera.
- Floating circular **Text / Draw / Crop** buttons leave the canvas visible and interactive between them. Only the active options have a shared surface. The text panel replaces the tools while editing and sits flush above the keyboard. Text and ink use the same swatches, hue, saturation, brightness and hex controls. **Text** creates a caption centered in the visible image intersection with live text, offline fonts and color choices. Tap visible text to edit that caption. Drag a caption to the trash target to remove it. Caption semantics and the text field keyboard shortcut also offer removal. Tap an empty visible part of the image to close editing. The controls preserve the viewport and zoom. If they cover an existing selection, temporarily lift the preview just enough to reveal it, centering an oversized selection. Restore the prior view on dismissal unless the user has panned or zoomed.
- Each caption keeps its own content, font, color and dark shadow, position, scale and rotation. Drag or pinch and twist starting on a caption to transform it directly. Captions may extend beyond the image edge and remain editable wherever visible in the viewport.
- **Draw** uses one finger for colored strokes with adjustable width and stroke undo/redo. Two fingers pan and zoom. A tap on existing text opens its editor.
- **Crop** edits a pixel-aligned, reversible frame with horizontal mirror and reset. Edge drags must start near the rectangle, not along its extensions into the margins. Apply, Preview and tool switches retain the selection. Back restores the frame at entry. Mirror reflects the source, ink and caption positions while preserving readable text.
- Actual GIF files animate in the same editor. Apply the same captions, ink, crop and mirror to every frame. Preserve the decoded frame sequence, delays, loop behavior and binary transparency in a separate GIF. The selected rendition must supply GIF bytes. Timeline autoplay settings do not govern deliberate editing.
- For still images, render a separate JPEG for the result preview. A cropped JPEG uses the selected rectangle’s pixel dimensions. An uncropped JPEG uses the full oriented image dimensions. Preview and export share image coordinates and a white background for transparent source pixels. Export clips the composition to the selected bounds. Camera zoom and pan affect the preview only.
- **Preview** shows the rendered JPEG or animated GIF with dimensions and a read-only source label. Share without importing, or use **Edit** to return to the composition. Back from an unsaved preview also returns to editing. Only **Save to Local Media** imports the result. After it succeeds, **Open in Local Media** opens the exact saved item. Back from that item returns to the result, and Back from the saved result returns to the original Viewer.
- Eligible videos open the existing GIF exporter directly, with the same trim, preview, output and destination controls as **Share → Create GIF**. The exporter currently accepts MP4 and WebM inputs. The Share shortcut retains its platform support and source rules.
- For remote video in **Viewer → Remix** and **Share → Create GIF**, keep the original site, account and transport authorization until the complete download is secured in a private temporary file. Local filters and blacklists govern display, not deliberate downloads. Cancel interrupted or revoked acquisition and reject partial responses. The final source check occurs when the download returns its lease, **before local inspection**. Inspection must still reject invalid video and release the file, but losing source access cannot interrupt it. Trim, preview, conversion, sharing, device save, Local Media and nested Remix use local bytes and captured attribution (including the portable post link) without fetching again. Opening the original or fetching new bytes still requires authorization. Keep destination checks, explicit cancellation and temporary file cleanup on exit. This exception does not apply to direct image or GIF sources or change local video behavior.
- On Android the completed conversion also offers **Save to Local Media** and **Remix**. Either action uses the exact generated GIF. Remix can start before or after import. Only an explicit save adds a copy. Back returns to the completed GIF, with the original device save and share actions available.

## Metadata / identity

- Copy meaningful semantic metadata from the source (tags and categories, rating if known, relevant source information) to the **new** local item. Recalculate SHA-256, MD5, format, size, dimensions and timestamps for the output rather than copying the original byte identity.
- An optional plain `sourceMd5` field can record the exact source image's MD5, from source metadata only when it genuinely describes the edited input bytes, or from those bytes while editing. Do not invent a generalized `derivedFrom` link/parent graph.
- A simple editor-created marker may be useful for filtering, but do not require multiple redundant provenance fields or server post IDs. Do not silently embed unrelated private/local path metadata in output image EXIF.
- The saved local item can subsequently use #182's sharing flow.

## UI and behavior

Once a new caption has text, changing keyboard insets moves only the camera. Show one temporary gesture hint after the first caption. Text and ink offer six live presets that preserve opacity. **Custom Color** opens the advanced controls; cancelling restores the previous color and opacity.

Use established Kurumi actions and localized short labels. Back dismisses a picker or tool before leaving. Confirm actual abandonment of modified, unsaved work on Cancel or Back with **Discard Changes?** (**Keep Editing** / **Discard**). Do not persist drafts. A failed save keeps the composition available for editing and retry without publishing a partial local file.

Keep the rendered result separate from the library until the explicit **Save to Local Media** action completes. GIF rendering reports completed frames and the Local Media import reports staged bytes. Use indeterminate progress during stages without a known total. For remote sources, respect access revocation and avoid silently downloading a lower-quality sample while labeling it original.

## Acceptance / tests

- Verify that the decoded JPEG or GIF and its Local Media record both use the selected crop’s pixel width and height, or the full oriented width and height when uncropped.
- Multiple independently styled captions, tap-to-edit, direct transforms, independent camera zoom/pan, oriented images, 320 dp with enlarged text and IME, cancellation and save/reopen consistency.
- Remote and local originals unchanged, valid output in Local Media with new SHA-256, inherited meaningful metadata, and optional source MD5; duplicate edits of byte-identical results dedupe normally.
- Network/auth failures and unavailable original media fail safely; no stray partial files.
- Local and source-bound remote Viewer routing, with synthetic MP4 sources, cancelled and revoked preparation, verified GIF output and return, and the original Share shortcut. Host tests establish UI and routing behavior. Native Android acceptance remains pending.

## Deferred

Video overlay editing, video-frame extraction, complex text animation, filters, advanced typography and multi-track editing are outside this initial issue. Reevaluate those only after the simple still-image flow succeeds.
