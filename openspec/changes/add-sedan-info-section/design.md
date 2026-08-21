## Context

`apps/client/src/pages/Sedan.tsx` currently renders `<h1>Hello from Sedan</h1>` (see `add-landing-page-navbar`). It's mounted at `/sedan` via `App.tsx`'s `<Routes>` and rendered under the persistent `<Navbar />`. The app is Vite + React 19 + Tailwind CSS v4, with utility classes usable directly in JSX. `apps/client/src/assets/sedan.png` (854x477, landscape) already exists and is the only sedan image asset in the repo — despite the ticket calling for a "portrait image," no portrait-oriented sedan asset exists, so this design uses the existing landscape asset (see Risks). See proposal.md - Why for motivation.

## Goals / Non-Goals

**Goals:**
- Rewrite `Sedan.tsx` as a single self-contained page component with an image, a key-features list, and an advantages table, styled with Tailwind utility classes consistent with the rest of the app (matching `Navbar.tsx`'s dark/slate palette).
- Keep the structure simple enough to be reused as a template for `Suv.tsx`/`PickUp.tsx` in future tickets.

**Non-Goals:**
- Building a shared/reusable `VehicleInfoPage` component or extracting the table/list into shared components — only the Sedan page is in scope; premature abstraction is deferred until a second page needs the same shape.
- Sourcing or generating a new portrait-oriented image asset — this change uses the existing `sedan.png`.
- Any backend/data changes — content is static JSX, no CMS or API.

## Decisions

**Single static component, no shared abstraction yet.**
`Sedan.tsx` is rewritten in place as one component containing the image, an unordered features list, and a `<table>`, all with inline Tailwind classes. A shared `VehicleInfoSection` component was considered (to reuse for Suv/Pick-up later) but rejected for now: this is the first of its kind, and generalizing from a single instance risks the wrong abstraction. Future tickets adding Suv/Pick-up content can extract shared pieces once the second real instance exists.

**Content structure: image → features list → advantages table, top to bottom.**
Matches the ticket's explicit ordering ("at the top of the page... include key features... then also include a table"). Implemented as three stacked sections in a single column, consistent with the simple single-column layout style already used elsewhere in the app.

**Image asset: reuse existing `apps/client/src/assets/sedan.png`, imported and rendered via Vite's asset pipeline (`import sedanImage from '../assets/sedan.png'`).**
This matches how Vite/React projects reference local images (module import, not a public-path string) and requires no new asset. The image is landscape (854x477); it's rendered with `max-width`/`h-auto` Tailwind classes so it scales responsively rather than being force-cropped into a portrait frame, since forcing portrait aspect ratio would crop or distort the only available asset.

**Table content: static comparison of Sedan vs. SUV vs. Pick-up across fuel economy, comfort, handling, and cargo capacity.**
These four aspects were chosen as commonly-understood, non-technical differentiators a car-show visitor would care about, and directly satisfy the spec's requirement for a comparison table. Values are short qualitative labels (e.g. "High" / "Medium" / "Low") rather than numeric specs, since no real vehicle data source exists in this project.

## Risks / Trade-offs

- [Ticket asks for a "portrait image" but the only sedan asset is landscape] → Mitigation: use the existing asset scaled responsively rather than forcing a portrait crop that would distort or cut off the car; flagged here so it's a visible, intentional decision rather than an oversight.
- [No shared component for future Suv/Pick-up pages means likely near-duplicate code later] → Mitigation: acceptable for a single instance; extract a shared component when a second vehicle-info page is built.
- [Comparison table values are illustrative/qualitative, not sourced vehicle data] → Mitigation: acceptable for a car-show demo site; content can be revised later without a structural change (table shape stays the same).
