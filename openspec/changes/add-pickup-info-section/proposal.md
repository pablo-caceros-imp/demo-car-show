## Why

The Pick-up page currently renders only a placeholder heading ("Hello from Pick-up") with no real content. Visitors browsing the car show have no way to learn what a pick-up is or why they might prefer one, even though the navbar already links to this page. This change gives the Pick-up page real informational content, following the same pattern already established for the Sedan and SUV pages.

## What Changes

- Replace the Pick-up page's placeholder content with an informational section about the pick-up vehicle type.
- Display an image of a pick-up (`apps/client/src/assets/pickup.png`) at the top of the page.
- List key features of pick-ups: open cargo bed, towing and hauling capability, durable body-on-frame construction, and high ground clearance.
- Add a table summarizing pick-up advantages compared to Sedans and SUVs (e.g. cargo capacity, comfort, handling, fuel economy).

## Capabilities

### New Capabilities
(none — `vehicle-info-pages` was introduced by `add-sedan-info-section` and is not yet synced to `openspec/specs`)

### Modified Capabilities
- `vehicle-info-pages`: extends the informational content pattern (portrait image, key-features list, advantages-comparison table) to the Pick-up page.

## Impact

- **Code**: `apps/client/src/pages/PickUp.tsx` is rewritten to render the info section; a new `apps/client/src/assets/pickup.png` image asset is added.
- **Dependencies**: none added.
- **Scope**: client-side, Pick-up page only.
