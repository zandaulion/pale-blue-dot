# App Store page

`build-listing.py` makes `listing.json` from the Play listing (`store/listing.md`) and `extra.json`.
`store-page.mjs` puts it, and the pictures in `screenshots/`, into the App Store page's draft. It
runs when a commit whose message contains `[store page]` is pushed to the `testflight` branch.
It never submits.

The description is the finished app's. Before submitting:

- every feature it names must be in the app (see the steps in `../README.md`);
- the pictures must be retaken with the finished interface, from the `iOS` workflow's artifacts;
- the privacy and support pages must cover iPhone and iPad, not only Android.
