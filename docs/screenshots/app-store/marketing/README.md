# App Store gallery

Prepared locally on 30 December 2026 with the iPhone 1.2 fixture captures. The six images form one
continuous scene. Keep them in numeric order when uploading each set.

| Set | Upload files | Continuous proof | Approximate store spacing |
| --- | --- | --- | --- |
| 6.9-inch, 1320 × 2868 | [Six PNGs](iphone-6.9/) | [Strip](contact-sheet-iphone-6.9.png) | [Gallery](gallery-preview-iphone-6.9.png) |
| Medium, 1206 × 2622 | [Six PNGs](iphone-medium/) | [Strip](contact-sheet-iphone-medium.png) | [Gallery](gallery-preview-iphone-medium.png) |

The [product-page header](header/README.md) has a separate placement. Both gallery proofs are for review only.

The walking jug introduces the daily five. The dark screen shows how those goals can change, then
the Home Screen widgets bring the water button closer. The finished day leads to Journey and the
badges you keep. The closing jug is the 75-day badge. Its appearance in the foreground is an
illustration of the end goal. The captured badge grid still shows that badge locked.

All UI comes from [real screenshots on invented data](../../../app-store-listing.md#screenshots).
The [original device mockups](devices/README.md) show Today and Journey in hand, with closer views
of the silver phone on the other app screens. [devices.js](devices.js) projects the full-resolution
captures and camera cutout onto each display and clips the glass to the bezel. The three widgets are
individual crops of the same placed Home Screen. The dark capture is a different example of the
five goals and the final grid shows a later day.

## Rebuild

With Node.js 20.9 or newer and npm, from the repository root, run

```sh
cd scripts/app-store
npm ci
npm run setup
npm run render
npm run render -- --header
```

Setup installs the matching Chromium headless shell. On Linux, install Playwright's system
dependencies if the host lacks them. Rendering uses local assets and Inter Tight from the locked
Fontsource package. It requires no Apple account or simulator.

[frames.json](frames.json) sets the order, sources and copy. The phone values are the device
image name, centre x and y within the frame, scale and clockwise degrees. The widget values give source y, display y and
clockwise degrees. Copy values are top y and headline size. [template.html](template.html) draws
the whole strip in 1320 px columns. [art.css](art.css) supplies the shared colours and type.

The [renderer](../../../../scripts/app-store/render.mjs) checks caption margins, loads the images
and font, captures the entire strip at each target resolution and cuts the frames without rescaling.
The full run refreshes the [manifest](render-manifest.json) with input and export hashes, byte sizes
and caption bounds. For a partial run, append `-- --size iphone-medium` or `-- --frame 04-day-done`.
Always run both full renders and inspect the results before submission.
