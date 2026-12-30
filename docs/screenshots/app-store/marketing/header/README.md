# Product-page header

The **Header** placement submitted with 1.2.1 uses `header-3840x1646.png`. The two layouts
share the gallery's colours, headline, walking jug and track. The badges at the edges are decorative
and may disappear on smaller screens. The universal alternative remains a local export.

| File | Safe area | Narrow preview |
| --- | --- | --- |
| [3840 × 1646 PNG](header-3840x1646.png), preferred wide layout | [Guide](header-3840x1646-safe-area-preview.png) · [Crop](header-3840x1646-safe-area-crop.png) | [402 px](header-3840x1646-iphone-crop-preview.png) |
| [5244 × 2950 PNG](header-5244x2950.png), universal alternative | [Guide](header-5244x2950-safe-area-preview.png) · [Crop](header-5244x2950-safe-area-crop.png) | [402 px](header-5244x2950-iphone-crop-preview.png) |

The 1.2.1 crop check used the processed image returned by Apple's API. App Store Connect's
device Preview remains a separate check. The orange
guides use the [rectangles measured from Apple's template](../../../../app-store-visuals-research.md#safe-areas-measured-directly-from-apples-template).
The phone previews show those rectangles at 402 px wide. Device crops can differ.

[Rebuild instructions](../README.md#rebuild) cover both sizes. [header.json](header.json) stores
the wording, dimensions and safe areas. [template.html](template.html) composes the app's transparent
jug mark and its 1, 3, 7 and 14-day badges. The renderer checks the headline and jug against the
safe area, exports opaque RGB PNGs and writes [hashes and bounds](render-manifest.json).
