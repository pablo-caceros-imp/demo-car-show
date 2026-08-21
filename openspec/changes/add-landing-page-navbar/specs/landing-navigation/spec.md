## Purpose

Lets visitors navigate between the Home, Sedan, Suv, Pick-up, and About sections of the car show landing site via a persistent navigation bar and client-side routes, without full page reloads.

## ADDED Requirements

### Requirement: Persistent navigation bar
The system SHALL display a navigation bar with links labeled Home, Sedan, Suv, Pick-up, and About on every page of the application.

#### Scenario: Navbar visible on the landing page
- **WHEN** a visitor loads the application at `/`
- **THEN** a navigation bar is displayed containing the links Home, Sedan, Suv, Pick-up, and About

#### Scenario: Navbar visible on every route
- **WHEN** a visitor navigates to any of `/`, `/sedan`, `/suv`, `/pick-up`, or `/about`
- **THEN** the same navigation bar with all five links is displayed on that page

### Requirement: Client-side navigation without full reload
The system SHALL navigate between sections using client-side routing when a navbar link is activated, without triggering a full browser page reload.

#### Scenario: Clicking a navbar link updates the view in place
- **WHEN** a visitor clicks the "Sedan" link in the navbar while on any page
- **THEN** the browser URL changes to `/sedan` and the page content updates to the Sedan section without a full page reload

### Requirement: Route for each navigation section
The system SHALL expose a distinct route for each navigation section: `/` for Home, `/sedan` for Sedan, `/suv` for Suv, `/pick-up` for Pick-up, and `/about` for About.

#### Scenario: Home route renders landing content
- **WHEN** a visitor navigates to `/`
- **THEN** the existing landing page content is displayed

#### Scenario: Sedan route renders placeholder content
- **WHEN** a visitor navigates to `/sedan`
- **THEN** the page displays the text "Hello from Sedan"

#### Scenario: Suv route renders placeholder content
- **WHEN** a visitor navigates to `/suv`
- **THEN** the page displays the text "Hello from Suv"

#### Scenario: Pick-up route renders placeholder content
- **WHEN** a visitor navigates to `/pick-up`
- **THEN** the page displays the text "Hello from Pick-up"

#### Scenario: About route renders placeholder content
- **WHEN** a visitor navigates to `/about`
- **THEN** the page displays the text "Hello from About"

### Requirement: Active link indication
The system SHALL visually indicate which navigation link corresponds to the currently displayed route.

#### Scenario: Active link is highlighted
- **WHEN** a visitor is on the `/about` route
- **THEN** the "About" link in the navbar is styled distinctly from the other, inactive links
