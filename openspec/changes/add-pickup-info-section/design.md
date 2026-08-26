## Context

See `proposal.md` for motivation. `apps/client/src/pages/PickUp.tsx` currently renders only a placeholder heading. The Sedan and SUV pages already demonstrate the intended layout, styling, and data structure for vehicle information pages.

## Goals / Non-Goals

**Goals:**
- Replace the Pick-up placeholder page with a styled informational section matching the Sedan and SUV pages.
- Add a new pick-up image asset and render it at the top of the page.
- List four key pick-up features and a comparison table with Sedan, SUV, and Pick-up columns.

**Non-Goals:**
- No changes to routing, the navbar, or other pages.
- No new dependencies.
- No backend or API changes.

## Decisions

- **Reuse the existing page pattern**: Use the same Tailwind CSS classes, component structure, and table layout as `Sedan.tsx` and `Suv.tsx`. This keeps the three vehicle pages visually consistent and minimizes new design work.
- **Image asset**: Add `apps/client/src/assets/pickup.png` and import it in `PickUp.tsx` exactly as `Sedan.tsx` imports `sedan.png` and `Suv.tsx` imports `suv.png`. The asset itself is not part of the design doc; implementation will source or create an appropriate image.
- **Comparison aspects**: Use the same four aspects as the Sedan and SUV tables (fuel economy, comfort, handling, cargo capacity) so the three tables are directly comparable.
- **Pick-up ratings in the comparison table**: Use ratings that accurately reflect a pick-up's typical strengths and weaknesses relative to sedans and SUVs.

## Risks / Trade-offs

- **[Risk] No pick-up image asset exists in the repo yet** → **Mitigation**: The implementation step should add `apps/client/src/assets/pickup.png`. If a suitable image is not available, a placeholder or generated asset can be used, but the page must still render an image element at the top of the content.
- **[Risk] Copying the same layout could lead to drift later** → **Mitigation**: This is acceptable for the current scope; extracting a shared vehicle-info component is out of scope but could be considered in a future refactor.
