All tasks in this change are frontend tasks, scoped to `apps/client`.

## 1. [frontend] SUV page content

- [ ] 1.1 In `apps/client/src/pages/Suv.tsx`, remove the placeholder `<h1>Hello from Suv</h1>` and import `apps/client/src/assets/suv.png`.
- [ ] 1.2 Render the SUV image at the top of the page with a descriptive `alt` attribute (e.g. "SUV"), styled with Tailwind classes so it scales responsively (e.g. `max-w-*`, `h-auto`, centered), matching `Sedan.tsx`'s image styling.
- [ ] 1.3 Add a heading/intro line introducing the SUV vehicle type.
- [ ] 1.4 Add a key-features list covering ground clearance, cabin/cargo space, all-wheel/four-wheel drive capability, and towing capacity.
- [ ] 1.5 Add a table summarizing SUV advantages compared to Sedan and Pick-up across fuel economy, comfort, handling, and cargo capacity, styled with Tailwind classes consistent with `Sedan.tsx`'s table.

## 2. [frontend] Verification

- [ ] 2.1 Run `npm run lint --workspace=client` and confirm 0 errors.
- [ ] 2.2 Run `npm run build --workspace=client` and confirm 0 errors.
- [ ] 2.3 Run `npm run dev --workspace=client`, open a browser preview at `/suv`, and confirm the image, key-features list, and advantages table are all displayed and the "Hello from Suv" placeholder text is gone.
