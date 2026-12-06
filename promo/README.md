# Hera promo kit

Graphics, video and copy for promoting Hera. Every screenshot is from the real app, running in
the iPhone 18 Pro Max Simulator (and the iPad and Mac previews), with a sample business: Clay
Corner, a pottery studio, planning an open house.

## What's in it

| Folder | What | Where it goes |
|---|---|---|
| `appstore/iphone-6.9/` | 6 App Store screenshots, 1290 × 2796, no transparency | App Store Connect → your app → iOS → **6.9" Display** (iPhone screenshots). Upload in order 01–06. Apple scales them down for smaller iPhones. |
| `social/instagram-post-*.png` | 3 square posts, 1080 × 1080 | Instagram and Facebook feed posts, LinkedIn image posts |
| `social/story-*.png` | 2 vertical images, 1080 × 1920 | Instagram and Facebook Stories, TikTok photo posts, WhatsApp status. Text is kept out of the top and bottom 250 px, where Instagram puts its own buttons. |
| `social/landscape-*.png` | 2 images, 1200 × 675 | X posts, LinkedIn and Facebook link/image posts, Bluesky |
| `web/hero-1920x1080.png` | Hero banner | Website header, YouTube/X/LinkedIn banner (crop to fit), press kit, slides |
| `video/hera-promo-vertical.mp4` | 39 s captioned promo, 1080 × 1920 | Reels, TikTok, YouTube Shorts, Stories |
| `video/hera-promo-landscape.mp4` | Same, 1920 × 1080 | X, LinkedIn, YouTube, website |
| `video/hera-walkthrough-raw.mp4` | The raw screen recording the promos are cut from | Source for editing (large: about 100 MB) |
| `screens/` | The real app screenshots used above (1320 × 2868 Simulator captures, plus iPad/Mac previews) | Press kit, support pages, your own edits |
| `COPY.md` | Taglines, App Store text, captions for each platform, video scripts, press blurb, beta invite email, brand guide | Paste from here |
| `make-promo.swift`, `make-video.swift` | The scripts that draw all of the above | Re-run after changing screens or wording |
| `tools/mock-promo-server.mjs` | A stand-in server that returns the sample Launch Kit, for retaking screenshots | Only for screenshots |

Which caption goes with which graphic is listed next to each caption in `COPY.md`.

### TikTok handle

"Follow on TikTok @nathanjohnson014", with a music-note symbol, appears on the 3 Instagram posts,
the 2 stories, the 2 landscape images, the web banner and both videos' end cards. It is
**deliberately left off the App Store screenshots and the App Store text in `COPY.md`**: Apple's
App Review Guidelines don't allow screenshots or metadata to promote other platforms or
apps. To change the handle, edit `tiktokHandle` in `make-promo.swift` and `tiktokLine` in
`make-video.swift`, then run both scripts again.

The videos are silent. Add music, or record the voiceover from the scripts in `COPY.md`, in
iMovie, CapCut or Instagram's editor.

### Strongest pieces

- `appstore/iphone-6.9/01-just-talk.png`: first App Store screenshot, the hero.
- `appstore/iphone-6.9/03-approve.png`: the approval promise on the dark background.
- `social/instagram-post-3-launch-kit.png`: two phones, poster and Launch Kit.
- `video/hera-promo-vertical.mp4`: the whole flow in under 40 seconds.

### Screens not used in the graphics (and why)

- `sim-settings.png` shows "Developer token / Staging access" (a development sign-in), and
  `sim-accounts.png` shows "Coming soon" for Instagram & Facebook, X and eBay. Don't use them
  publicly.
- `sim-create-intro.png` (the "How Hera works" card) has a charging battery in the status bar.
- `sim-review-listing.png` shows an eBay listing ready to approve. eBay publishing isn't live yet,
  so keep it out of marketing until it is.

## Regenerate

From the repo root:

```bash
swift promo/make-promo.swift     # all PNGs in appstore/, social/ and web/ (a few seconds)
swift promo/make-video.swift     # both videos (about 40 seconds); add --stills to save check frames to /tmp
```

Both need only macOS and Xcode's Swift. The text is fitted to its box automatically. If a line
can't fit even at the smallest size, the script stops with an error instead of cutting it off.
Headlines and captions are near the top of each function in the scripts.

## Retaking the screenshots

The app connects to the production server in every build, so the screenshots came from a
temporary copy of the app with the server address cleared (`AppConfig.serverURL = nil`). That
copy lives outside the repo, and the app's code wasn't changed.

1. `node promo/tools/mock-promo-server.mjs` (port 4481).
2. Copy `app/` to a temporary folder, set `serverURL` and `supabaseURL` to `nil` in
   `CyberCompanion/Networking/AppConfig.swift` **in the copy**, and build it for the Simulator:
   `xcodebuild -project CyberCompanion.xcodeproj -scheme CyberCompanion -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -derivedDataPath dd build`
3. Install and launch it pointed at the mock:
   `xcrun simctl install booted dd/Build/Products/Debug-iphonesimulator/CyberCompanion.app`
   `SIMCTL_CHILD_CC_SERVER_URL=http://localhost:4481 SIMCTL_CHILD_CC_ACCESS_TOKEN=dev xcrun simctl launch booted com.natty2027.hera`
4. `xcrun simctl status_bar booted override --time 9:41 --batteryState discharging --batteryLevel 100`
5. Choose Launch and type "Open house at Clay Corner this Saturday 10 to 2. Free, all ages, at 12 Main St."
   Then capture with `xcrun simctl io booted screenshot promo/screens/sim-<name>.png`, keeping the
   file names above.
6. Record video with `xcrun simctl io booted recordVideo --codec h264 promo/video/hera-walkthrough-raw.mp4`.
   If the timing changes, update `segments` and `captions` at the top of `make-video.swift`.

Running the app from Xcode afterwards puts the normal build back on the Simulator.

## Before posting

- Replace **[TestFlight link]**, **[website]** and **[support email]** in `COPY.md`.
- Read "What not to claim (yet)" at the end of `COPY.md`.
- The videos and raw recording are large (about 160 MB together). Consider Git LFS, or add
  `promo/video/*.mp4` to `.gitignore`, before committing.
