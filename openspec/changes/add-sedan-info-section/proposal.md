## Why

The Sedan page currently renders only a placeholder heading ("Hello from Sedan") with no real content. Visitors browsing the car show have no way to learn what a sedan is or why they might prefer one, even though the navbar already links to this page. This change gives the Sedan page real informational content so it's useful on its own, ahead of any future model-specific content.

## What Changes

- Replace the Sedan page's placeholder content with an informational section about the sedan vehicle type.
- Display a portrait-oriented image of a sedan (`apps/client/src/assets/sedan.png`) at the top of the page.
- List key features of sedans: door design (4-door layout), separate enclosed trunk, passenger comfort, and handling.
- Add a table summarizing sedan advantages compared to SUVs and Pick-ups (e.g. fuel economy, comfort, handling, cargo capacity).

## Capabilities

### New Capabilities
- `vehicle-info-pages`: informational content sections for vehicle-type pages (starting with Sedan), including a portrait image, a key-features list, and an advantages-comparison table.

### Modified Capabilities
(none — no existing specs cover Sedan page content; the `landing-navigation` spec only covers routing/navbar, which is unchanged)

## Impact

- **Code**: `apps/client/src/pages/Sedan.tsx` is rewritten to render the info section; existing `apps/client/src/assets/sedan.png` is used as the portrait image.
- **Dependencies**: none added.
- **Scope**: client-side, Sedan page only. Suv and Pick-up pages remain placeholders (future work, same pattern can be reused).
