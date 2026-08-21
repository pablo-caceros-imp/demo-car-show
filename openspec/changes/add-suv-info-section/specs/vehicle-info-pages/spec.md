## ADDED Requirements

### Requirement: SUV page displays a vehicle image
The system SHALL display an image of an SUV at the top of the SUV page.

#### Scenario: Image visible on page load
- **WHEN** a visitor navigates to `/suv`
- **THEN** an image of an SUV is displayed at the top of the page content, above the key features and advantages table

### Requirement: SUV page lists key features
The system SHALL display a list of key SUV features on the SUV page, including ground clearance, cabin/cargo space, drivetrain capability, and towing capacity.

#### Scenario: Key features visible
- **WHEN** a visitor navigates to `/suv`
- **THEN** the page displays a list of SUV features that includes its raised ground clearance, its spacious cabin and cargo room, its all-wheel/four-wheel drive capability, and its towing capacity

### Requirement: SUV page shows an advantages comparison table
The system SHALL display a table on the SUV page summarizing SUV advantages compared to Sedans and Pick-ups.

#### Scenario: Comparison table visible
- **WHEN** a visitor navigates to `/suv`
- **THEN** the page displays a table with a row per comparison aspect (e.g. fuel economy, comfort, handling, cargo capacity) and a column for Sedan, SUV, and Pick-up

### Requirement: SUV page no longer shows placeholder content
The system SHALL NOT display the placeholder text "Hello from Suv" on the SUV page.

#### Scenario: Placeholder replaced
- **WHEN** a visitor navigates to `/suv`
- **THEN** the page does not display the text "Hello from Suv"
