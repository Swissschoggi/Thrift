# Testing

## Unit tests

The `ThriftTapTests` XCTest target covers trip planning, shop filters/sorting,
community report sync merging, and the extracted `LocationStore`, `TripStore`,
and `PhotosStore` state. Tests run against the app as their host but do not
require a Supabase session or network access.

### Locally

Open `ThriftTap.xcodeproj` in Xcode, select the `ThriftTap` scheme, and press
`Cmd+U`. Or run from the command line:

```sh
xcodebuild test \
  -project ThriftTap.xcodeproj \
  -scheme ThriftTap \
  -destination "platform=iOS Simulator,name=iPhone 16"
```

To run a single test class:

```sh
xcodebuild test \
  -project ThriftTap.xcodeproj \
  -scheme ThriftTap \
  -destination "platform=iOS Simulator,name=iPhone 16" \
  -only-testing:ThriftTapTests/TripPlannerTests
```

### CI

`.github/workflows/build-ipa.yml` has a `test` job that runs `xcodebuild test`
on every pull request and push to `main`. The existing `build` job still
produces the unsigned IPA.

## Backend / Edge Functions

Integration tests for Supabase and the Edge Functions are not set up yet. See
the P2 tasks in the project brief.
