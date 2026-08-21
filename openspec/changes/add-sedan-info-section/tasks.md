All tasks in this change are frontend tasks, scoped to `apps/client`.

## 1. [frontend] Sedan page content

- [ ] 1.1 In `apps/client/src/pages/Sedan.tsx`, remove the placeholder `<h1>Hello from Sedan</h1>` and import `apps/client/src/assets/sedan.png`.
- [ ] 1.2 Render the sedan image at the top of the page with a descriptive `alt` attribute (e.g. "Sedan"), styled with Tailwind classes so it scales responsively (e.g. `max-w-*`, `h-auto`, centered).
- [ ] 1.3 Add a heading/intro line introducing the sedan vehicle type.
- [ ] 1.4 Add a key-features list covering door design (4-door layout), separate enclosed trunk, passenger comfort, and handling.
- [ ] 1.5 Add a table summarizing sedan advantages compared to SUV and Pick-up across fuel economy, comfort, handling, and cargo capacity, styled with Tailwind classes consistent with the app's existing dark/slate palette.

## 2. [frontend] Verification

- [ ] 2.1 Run `npm run lint --workspace=client` and confirm 0 errors.
- [ ] 2.2 Run `npm run build --workspace=client` and confirm 0 errors.
- [ ] 2.3 Run `npm run dev --workspace=client`, open a browser preview at `/sedan`, and confirm the image, key-features list, and advantages table are all displayed and the "Hello from Sedan" placeholder text is gone.
