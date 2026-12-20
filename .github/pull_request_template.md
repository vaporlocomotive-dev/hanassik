## Summary

<!-- Describe what changed and why. -->

## Security and privacy

- [ ] No secrets, credentials, private attachments, or local machine paths are included in the diff, screenshots, or PR description.
- [ ] Local-only storage, Android backup/cleartext restrictions, web CSP, and centralized attachment/backup limits remain intact.

## Validation

- [ ] `dart format --set-exit-if-changed lib test`
- [ ] `flutter analyze`
- [ ] `flutter test`
- [ ] `flutter build web`
- [ ] Android smoke check (or N/A if no UI/Android changes)
