# Prism

Your songs, your playlists, all behind a bit of glass. Needs iOS 26 or later.

## Features
- Playlists, with PlayMix blends between songs
- Offline songs: import, background and lock screen playback
- Cover art and song info (iTunes Search), lyrics (LRCLIB)
- YouTube on Home: liked videos and playlists (Google sign-in)
- Search your songs, or press Enter to search YouTube

## Build the IPA
1. On github.com, create a new repository named `Prism`.
2. Choose "uploading an existing file", drag in `App`, `project.yml` and `README.md`, then Commit changes.
3. Add file > Create new file, name it `.github/workflows/build.yml`.
4. Paste in the contents of the same file from the zip, then Commit changes.
5. Open the repo's Actions tab and wait for Build IPA.
6. Download `Prism.ipa` from Releases.

## Install from Windows
1. Install Sideloadly, plus iTunes and iCloud from Apple's site (not the Microsoft Store versions).
2. Plug in your iPhone and tap Trust.
3. Drag `Prism.ipa` into Sideloadly, enter your Apple ID and click Start.
4. On the iPhone, turn on Settings > Privacy & Security > Developer Mode.
5. If asked, trust your Apple ID under Settings > General > VPN & Device Management.

With a free Apple ID, refresh the app every 7 days.

## YouTube setup
1. In Google Cloud Console, enable YouTube Data API v3.
2. Set up the OAuth consent screen and add yourself as a test user.
3. Create an OAuth client ID: type iOS, bundle ID `com.example.Prism`.
4. In Prism, tap the gear and paste the client ID (and API key, to search while signed out).

Never commit your API key to the repo.

## Limits
YouTube videos stay visible and don't play in the background or offline.
