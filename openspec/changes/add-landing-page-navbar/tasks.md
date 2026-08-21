All tasks in this change are frontend tasks, scoped to `apps/client`.

## 1. [frontend] Dependency setup

- [ ] 1.1 Add `react-router-dom` to `apps/client/package.json` dependencies (run `npm install react-router-dom --workspace=client` or equivalent) and verify it resolves with the existing React 19 setup.

## 2. [frontend] Page components

- [ ] 2.1 Create `apps/client/src/pages/Home.tsx` containing the existing landing content (the `<h1>Car Show</h1>` currently in `App.tsx`).
- [ ] 2.2 Create `apps/client/src/pages/Sedan.tsx` rendering "Hello from Sedan".
- [ ] 2.3 Create `apps/client/src/pages/Suv.tsx` rendering "Hello from Suv".
- [ ] 2.4 Create `apps/client/src/pages/PickUp.tsx` rendering "Hello from Pick-up" (component file name `PickUp.tsx`, mounted at route path `/pick-up`).
- [ ] 2.5 Create `apps/client/src/pages/About.tsx` rendering "Hello from About".

## 3. [frontend] Navbar component

- [ ] 3.1 Create `apps/client/src/components/Navbar.tsx` with a Tailwind-styled `<nav>` containing `NavLink`s for Home (`/`, with `end`), Sedan (`/sedan`), Suv (`/suv`), Pick-up (`/pick-up`), and About (`/about`).
- [ ] 3.2 Style the navbar with Tailwind utility classes (e.g. flex layout, spacing, background/text colors) and use `NavLink`'s `isActive` render prop to visually distinguish the active link from inactive ones.

## 4. [frontend] Router wiring

- [ ] 4.1 In `apps/client/src/main.tsx`, wrap `<App />` in `<BrowserRouter>` from `react-router-dom`.
- [ ] 4.2 In `apps/client/src/App.tsx`, render `<Navbar />` followed by a `<Routes>` block with `<Route>` entries mapping `/` → `Home`, `/sedan` → `Sedan`, `/suv` → `Suv`, `/pick-up` → `PickUp`, `/about` → `About`.

## 5. [frontend] Verification

- [ ] 5.1 Run `npm run lint --workspace=client` and confirm 0 errors.
- [ ] 5.2 Run `npm run build --workspace=client` and confirm 0 errors.
- [ ] 5.3 Run `npm run dev --workspace=client`, open a browser preview, and manually click through all five navbar links, confirming each renders its expected content (Home shows the landing content; Sedan/Suv/Pick-up/About show their "Hello from X" text) without a full page reload, and that the active link is visually highlighted.
