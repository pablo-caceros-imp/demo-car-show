## Context

`apps/client/src/pages/Suv.tsx` currently renders `<h1>Hello from Suv</h1>` (see `add-landing-page-navbar`). It's mounted at `/suv` via `App.tsx`'s `<Routes>` and rendered under the persistent `<Navbar />`. The app is Vite + React 19 + Tailwind CSS v4, with utility classes usable directly in JSX. `apps/client/src/assets/suv.png` (794x392, landscape) already exists and is the only SUV image asset in the repo — despite the ticket calling it a "portrait image," it is landscape, matching the same situation already handled for `sedan.png` in `add-sedan-info-section`. The Sedan page was already rebuilt with an image → key-features list → advantages table structure in that prior change; this change follows the same structure and Tailwind styling for consistency. See proposal.md - Why for motivation.

## Goals / Non-Goals

**Goals:**
- Rewrite `Suv.tsx` as a single self-contained page component with an image, a key-features list, and an advantages table, styled with Tailwind utility classes matching `Sedan.tsx`'s existing look (dark/slate palette, same spacing and typography).
- Keep the structure consistent with `Sedan.tsx` so a future `PickUp.tsx` can follow the same pattern.

**Non-Goals:**
- Building a shared/reusable `VehicleInfoPage` component or extracting the table/list into shared components — `Sedan.tsx` already established this as a single-instance pattern; extracting a shared component is deferred until Pick-up also needs it (a third instance makes the abstraction clearer).
- Sourcing or generating a new portrait-oriented image asset — this change uses the existing `suv.png`.
- Any backend/data changes — content is static JSX, no CMS or API.

## Decisions

**Single static component mirroring `Sedan.tsx`, no shared abstraction yet.**
`Suv.tsx` is rewritten in place as one component containing the image, an unordered features list, and a `<table>`, all with inline Tailwind classes, structurally mirroring `Sedan.tsx`. Introducing a shared `VehicleInfoSection` component was considered again here (now that two instances would exist) but deferred: keeping the second instance as a plain copy keeps this change small and low-risk, and the extraction can happen cleanly once Pick-up is built and the shared shape is proven across three usages.

**Content structure: image → features list → advantages table, top to bottom.**
Matches the ticket's explicit ordering and the same structure used on the Sedan page, for visual consistency across vehicle-type pages.

**Image asset: reuse existing `apps/client/src/assets/suv.png`, imported and rendered via Vite's asset pipeline (`import suvImage from '../assets/suv.png'`).**
Consistent with how `Sedan.tsx` imports `sedan.png`. The image is landscape (794x392); it's rendered with the same `max-w-xl`/`h-auto` Tailwind classes as the Sedan page so it scales responsively rather than being force-cropped into a portrait frame.

**Table content: static comparison of Sedan vs. SUV vs. Pick-up across fuel economy, comfort, handling, and cargo capacity.**
Reuses the same comparison aspects and column order as the Sedan page's table for a consistent cross-page comparison, with values reflecting SUV's typical strengths (cargo capacity, moderate comfort/handling) rather than Sedan's.

## Risks / Trade-offs

- [Ticket asks for a "portrait image" but the only SUV asset is landscape] → Mitigation: use the existing asset scaled responsively, matching the precedent already set on the Sedan page; flagged here so it's a visible, intentional decision rather than an oversight.
- [Still no shared component after a second near-duplicate vehicle-info page] → Mitigation: acceptable for now; revisit extraction when Pick-up (a third instance) is built.
- [Comparison table values are illustrative/qualitative, not sourced vehicle data] → Mitigation: acceptable for a car-show demo site; content can be revised later without a structural change (table shape stays the same).
