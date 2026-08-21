## Why

The SUV page currently renders only a placeholder heading ("Hello from Suv") with no real content. Visitors browsing the car show have no way to learn what an SUV is or why they might prefer one, even though the navbar already links to this page. This change gives the SUV page real informational content, following the same pattern already established for the Sedan page (`add-sedan-info-section`).

## What Changes

- Replace the SUV page's placeholder content with an informational section about the SUV vehicle type.
- Display an image of an SUV (`apps/client/src/assets/suv.png`) at the top of the page.
- List key features of SUVs: raised ride height/ground clearance, spacious cabin and cargo room, all-wheel/four-wheel drive capability, and towing capacity.
- Add a table summarizing SUV advantages compared to Sedans and Pick-ups (e.g. cargo capacity, comfort, handling, fuel economy).

## Capabilities

### New Capabilities
(none — `vehicle-info-pages` was introduced by `add-sedan-info-section` and is not yet synced to `openspec/specs`)

### Modified Capabilities
- `vehicle-info-pages`: extends the informational content pattern (portrait image, key-features list, advantages-comparison table) to the SUV page.

## Impact

- **Code**: `apps/client/src/pages/Suv.tsx` is rewritten to render the info section; existing `apps/client/src/assets/suv.png` is used as the image.
- **Dependencies**: none added.
- **Scope**: client-side, SUV page only. Pick-up page remains a placeholder (future work, same pattern can be reused).
