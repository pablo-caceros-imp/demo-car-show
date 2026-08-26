## ADDED Requirements

### Requirement: Pick-up page displays a vehicle image
The system SHALL display an image of a pick-up truck at the top of the Pick-up page.

#### Scenario: Image visible on page load
- **WHEN** a visitor navigates to `/pick-up`
- **THEN** an image of a pick-up truck is displayed at the top of the page content, above the key features and advantages table

### Requirement: Pick-up page lists key features
The system SHALL display a list of key pick-up features on the Pick-up page, including an open cargo bed, towing and hauling capability, durable body-on-frame construction, and high ground clearance.

#### Scenario: Key features visible
- **WHEN** a visitor navigates to `/pick-up`
- **THEN** the page displays a list of pick-up features that includes its open cargo bed, its towing and hauling capability, its durable body-on-frame construction, and its high ground clearance

### Requirement: Pick-up page shows an advantages comparison table
The system SHALL display a table on the Pick-up page summarizing pick-up advantages compared to Sedans and SUVs.

#### Scenario: Comparison table visible
- **WHEN** a visitor navigates to `/pick-up`
- **THEN** the page displays a table with a row per comparison aspect (e.g. fuel economy, comfort, handling, cargo capacity) and a column for Sedan, SUV, and Pick-up

### Requirement: Pick-up page no longer shows placeholder content
The system SHALL NOT display the placeholder text "Hello from Pick-up" on the Pick-up page.

#### Scenario: Placeholder replaced
- **WHEN** a visitor navigates to `/pick-up`
- **THEN** the page does not display the text "Hello from Pick-up"
