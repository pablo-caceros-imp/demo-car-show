## Purpose

Gives vehicle-type pages (starting with Sedan) real informational content — an illustrative image, key features, and an advantages comparison — so visitors can learn about that vehicle type instead of seeing a placeholder.

## ADDED Requirements

### Requirement: Sedan page displays a vehicle image
The system SHALL display an image of a sedan at the top of the Sedan page.

#### Scenario: Image visible on page load
- **WHEN** a visitor navigates to `/sedan`
- **THEN** an image of a sedan is displayed at the top of the page content, above the key features and advantages table

### Requirement: Sedan page lists key features
The system SHALL display a list of key sedan features on the Sedan page, including door design, trunk design, passenger comfort, and handling.

#### Scenario: Key features visible
- **WHEN** a visitor navigates to `/sedan`
- **THEN** the page displays a list of sedan features that includes its door design, its separate trunk, passenger comfort, and handling

### Requirement: Sedan page shows an advantages comparison table
The system SHALL display a table on the Sedan page summarizing sedan advantages compared to SUVs and Pick-ups.

#### Scenario: Comparison table visible
- **WHEN** a visitor navigates to `/sedan`
- **THEN** the page displays a table with a row per comparison aspect (e.g. fuel economy, comfort, handling, cargo capacity) and a column for Sedan, SUV, and Pick-up

### Requirement: Sedan page no longer shows placeholder content
The system SHALL NOT display the placeholder text "Hello from Sedan" on the Sedan page.

#### Scenario: Placeholder replaced
- **WHEN** a visitor navigates to `/sedan`
- **THEN** the page does not display the text "Hello from Sedan"
