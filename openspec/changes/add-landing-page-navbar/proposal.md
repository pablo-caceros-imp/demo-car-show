## Why

The landing page currently renders a single static view with no way to move between vehicle categories. Visitors need a way to browse Sedan, Suv, and Pick-up sections, and an About page, without a full page reload. There is no routing in the client app today, so this is needed before any category-specific content can be built.

## What Changes

- Add `react-router-dom` as a dependency of `apps/client`.
- Wrap the app in a `BrowserRouter` at the root of the client app.
- Add a Tailwind-styled `Navbar` component with links: Home, Sedan, Suv, Pick-up, About, using `NavLink` for active-link styling.
- Define routes for `/`, `/sedan`, `/suv`, `/pick-up`, `/about`.
- Add one page component per route: `/` renders the existing landing content ("Car Show" heading), the other four render minimal placeholder content ("Hello from Sedan", "Hello from Suv", "Hello from Pick-up", "Hello from About").
- Render the `Navbar` on every route via a shared layout.

## Capabilities

### New Capabilities
- `landing-navigation`: client-side routing and a Tailwind-styled navigation bar that lets visitors move between the Home, Sedan, Suv, Pick-up, and About pages without a full page reload.

### Modified Capabilities
(none — no existing specs in this repo yet)

## Impact

- **Dependencies**: adds `react-router-dom` to `apps/client/package.json`.
- **Code**: `apps/client/src/main.tsx` (or `App.tsx`) gains a `BrowserRouter`; new `Navbar` component and four placeholder page components added under `apps/client/src`; existing landing content moves into a `Home` page component.
- **Scope**: client-side only, no backend/API changes. Placeholder pages carry no real content (future work). No mobile hamburger/collapse menu beyond default Tailwind responsive utilities.
