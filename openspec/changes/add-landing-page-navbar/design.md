## Context

`apps/client` is a Vite + React 19 + Tailwind CSS v4 app. `src/main.tsx` mounts `<App />` from `src/App.tsx` into `#root`; `App.tsx` currently just renders an `<h1>Car Show</h1>`. There is no routing dependency and no `src/pages` or `src/components` layout convention yet — this change establishes it. Tailwind is wired via `@tailwindcss/vite` in `vite.config.ts`, so utility classes are usable directly in JSX with no extra config. See proposal.md - Why for motivation.

## Goals / Non-Goals

**Goals:**
- Establish a simple, conventional file layout for pages and shared UI components under `apps/client/src` that future tickets (real Sedan/Suv/Pick-up/About content) can build on.
- Keep the router and navbar wiring minimal and easy to extend with more routes/links later.

**Non-Goals:**
- Nested/dynamic routes, route-based code splitting, or data loaders (React Router's loader/action APIs) — plain `Routes`/`Route` is sufficient for five static pages.
- Mobile hamburger menu or collapsible nav — only default Tailwind responsive utility classes (e.g. wrapping, spacing) are used.
- Any real content, images, or data for Sedan/Suv/Pick-up/About.

## Decisions

**Router placement: `BrowserRouter` in `main.tsx`, `Routes` in `App.tsx`.**
`main.tsx` wraps `<App />` with `<BrowserRouter>` (alongside the existing `<StrictMode>`), and `App.tsx` renders a persistent `<Navbar />` plus a `<Routes>` block with one `<Route>` per section. This keeps `main.tsx` as pure bootstrapping and `App.tsx` as the app's layout/routing shell, matching the existing convention where `App.tsx` is the single top-level component. Alternative considered: put `BrowserRouter` inside `App.tsx` — rejected only for style; either works, but keeping the router next to `createRoot` in `main.tsx` mirrors common CRA/Vite examples and keeps `App.tsx` focused on layout.

**Layout component renders Navbar once, `Outlet`-free approach with explicit `Routes`.**
Rather than a `Layout` route wrapping children via `<Outlet />`, `App.tsx` renders `<Navbar />` once above a `<Routes>` tree with five sibling `<Route>` elements (`/`, `/sedan`, `/suv`, `/pick-up`, `/about`), each rendering its own page component directly as the `element`. This is simpler than introducing a layout route + `Outlet` for a case with no nested routes, while still guaranteeing the navbar is present on every route (it's outside `<Routes>` entirely, so it never unmounts on navigation).

**Navbar uses React Router's `NavLink`, not `Link`, for active-state styling.**
`NavLink`'s `className` callback receives `{ isActive }`, letting Tailwind classes toggle (e.g. `text-white` vs `text-slate-300`, or an underline/background on the active item) without manual `useLocation` comparisons. The Home link needs `end` (`<NavLink to="/" end>`) so it isn't shown as active on every other route (React Router only marks `/` active-by-prefix without `end`).

**File layout:**
```
apps/client/src/
  App.tsx                 # renders <Navbar /> + <Routes>
  main.tsx                # wraps <App /> in <BrowserRouter>
  components/
    Navbar.tsx             # Tailwind nav bar, 5 NavLinks
  pages/
    Home.tsx               # existing "Car Show" landing content
    Sedan.tsx               # "Hello from Sedan"
    Suv.tsx                 # "Hello from Suv"
    PickUp.tsx               # "Hello from Pick-up", route path /pick-up
    About.tsx               # "Hello from About"
```
This introduces `components/` and `pages/` directories as the first instance of that split in the codebase; both are plain, non-nested folders so later tickets can drop in more pages/components without restructuring.

**Placeholder pages are simple functional components with no shared abstraction.**
Given the scope (static "Hello from X" text) a shared `PlaceholderPage({ title })` component was considered but rejected: it would add an indirection layer for content that each future ticket will fully replace anyway. Each page is its own trivial component now, which is easier to evolve independently later.

**Dependency: `react-router-dom` (not `react-router` alone or a data-router setup like `createBrowserRouter`).**
`react-router-dom` is the standard package for browser-based React Router v6/v7 apps and matches the ticket's explicit instruction. `createBrowserRouter`/`RouterProvider` (the "data router" API) was considered but is unnecessary complexity for five static routes with no loaders/actions; the classic `<BrowserRouter>`/`<Routes>`/`<Route>` API is simpler and sufficient.

## Risks / Trade-offs

- [Adding a new top-level dependency (`react-router-dom`)] → Mitigation: it's the ticket's explicit, well-established choice; verify `npm run build`/`npm run lint` still pass after adding it.
- [`/pick-up` route uses a hyphenated path but the component is named `PickUp.tsx`] → Mitigation: this is a one-off naming mismatch (JS identifiers can't contain hyphens); document the mapping in tasks.md so implementers don't rename the route path to match the file name.
- [No shared placeholder component means four near-identical files] → Mitigation: acceptable given they're temporary scaffolding meant to be replaced by real content in future tickets; duplication cost is low.
