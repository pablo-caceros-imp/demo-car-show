All tasks in this change are frontend tasks, scoped to `apps/client`.

## 1. [frontend] Pick-up page content

- [ ] 1.1 Add a pick-up image asset at `apps/client/src/assets/pickup.png` (or an equivalent appropriate image file) so it can be imported by the Pick-up page.
- [ ] 1.2 In `apps/client/src/pages/PickUp.tsx`, remove the placeholder `<h1>Hello from Pick-up</h1>` and import `apps/client/src/assets/pickup.png`.
- [ ] 1.3 Render the pick-up image at the top of the page with a descriptive `alt` attribute (e.g. "Pick-up truck"), styled with Tailwind classes so it scales responsively (e.g. `max-w-*`, `h-auto`, centered), matching `Sedan.tsx`'s image styling.
- [ ] 1.4 Add a heading/intro line introducing the pick-up vehicle type.
- [ ] 1.5 Add a key-features list covering the open cargo bed, towing and hauling capability, durable body-on-frame construction, and high ground clearance.
- [ ] 1.6 Add a table summarizing pick-up advantages compared to Sedan and SUV across fuel economy, comfort, handling, and cargo capacity, styled with Tailwind classes consistent with `Sedan.tsx`'s table.

## 2. [frontend] Verification

- [ ] 2.1 Run `npm run lint --workspace=client` and confirm 0 errors.
- [ ] 2.2 Run `npm run build --workspace=client` and confirm 0 errors.
- [ ] 2.3 Run `npm run dev --workspace=client`, open a browser preview at `/pick-up`, and confirm the image, key-features list, and advantages table are all displayed and the "Hello from Pick-up" placeholder text is gone.
