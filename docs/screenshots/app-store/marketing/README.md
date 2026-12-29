# App Store marketing screenshots

Six English (UK) frames for 1.2, in upload order: the numbered PNGs in `iphone-6.9/` (1320 × 2868) and
`iphone-medium/` (1206 × 2622). The contact sheets are for review only.

| Frame | Caption | Screen |
| --- | --- | --- |
| 01 | One day. Five clear goals. | Today and the jug |
| 02 | Finish all five. Enjoy the moment. | The celebration of a finished day |
| 03 | 75 days, step by step. | Journey's path |
| 04 | Badges you keep. Even after a miss. | Journey's badges |
| 05 | Check in. Keep moving. | The three widgets on the Home Screen |
| 06 | Your goals. Your look. | Today in Dark with personal goals |

Captions make no claim about users, reviews, rankings or health. The generic 75-day wording is the app's own.

`frames.json` owns the captions, order, captures and themes; `template.html` the layout and the
[brand's](../../../brand.md) colours and type, flat and without gradients. The mark is the app icon. The phone
surround and Dynamic Island are drawn; everything inside is a real capture, scaled evenly, on invented data. Both
sizes use the 6.9-inch captures. How to capture and which fixture each frame uses is in
[the listing](../../../app-store-listing.md#screenshots).

## Rebuild

On macOS with Chrome and `chrome-devtools-axi`:

```sh
python3 -m venv .build/app-store-venv
.build/app-store-venv/bin/pip install Pillow==12.3.0
.build/app-store-venv/bin/python scripts/render-app-store-marketing.py
```

`--size iphone-6.9`, `--size iphone-medium` or `--frame 04-badges` renders a part; run it whole before an upload, for
both contact sheets and `render-manifest.json` (inputs, hashes and bounds). It fails on a clipped caption or a wrong
size. Render-only HTML with local paths stays in the ignored `.build/`.

The product-page header is a separate asset and still shows the design before 1.2: [header/README.md](header/README.md).
