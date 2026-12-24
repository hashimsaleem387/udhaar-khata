# Internal test: steps in the Play Console

1. **Create app**: name from `title.txt`, English (US), App, Free.
2. **Testing → Internal testing → Create new release.** Accept Play App
   Signing. Upload `build/app/outputs/bundle/release/app-release.aab`.
3. Release notes: paste `release_notes.txt`. Save, review, start the rollout.
4. **Testers**: make an email list (up to 100 Google accounts), then send them
   the opt-in link. They open it on the phone and install from Play.
5. **Before anyone signs in:** Test and release → Setup → App signing → copy the
   SHA-1 and SHA-256 of the **App signing key certificate** into Firebase →
   Project settings → Android app → Add fingerprint. Without it Google sign-in
   fails for everyone who installs from Play. (The upload key is not enough:
   Play signs the app again with its own key.)
6. App content: `data_safety.md`, `content_rating.md`, `reviewer_access.md`, and
   the privacy policy link. The page must be online first.
7. Store listing: `short_description.txt`, `full_description.txt`,
   `icon_512.png`, `feature_graphic_1024x500.png`, `screenshots/`.

Every new upload needs a higher number after the `+` in `pubspec.yaml`.
