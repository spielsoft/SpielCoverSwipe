# Contributing

Thank you for helping improve SpielCoverSwipe.

## Issues

Report bugs and request features in [GitHub Issues](https://github.com/spielsoft/SpielCoverSwipe/issues).
For a bug, include the platform and OS version, how you used `CoverSwipe` (a short code sample helps),
what you expected and what happened.

## Pull requests

- Keep a pull request to one change, and describe what it does and why.
- Keep the library generic and dependency-free. App-specific behaviour belongs in the app.
- Add or update tests in `Tests/SpielCoverSwipeTests` for behaviour you change, and update `README.md`
  when the public behaviour changes.
- Run the checks below before opening it. CI runs the same ones.

```sh
swift test
xcodebuild test -scheme SpielCoverSwipe -destination 'platform=iOS Simulator,name=<device>'
swift build --package-path Examples/CoverSwipeDemo
```

Input handling (touch, mouse, trackpad and keyboard) is not covered by the unit tests. If you change
it, try the demo app and say in the pull request what you checked.

## Licence

SpielCoverSwipe is licensed under the Apache License, Version 2.0. By contributing, you agree that your
contributions are licensed under the same terms (section 5 of the licence).
