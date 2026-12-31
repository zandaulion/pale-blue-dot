# App Store page

`build-listing.py` makes `listing.json` from the Play listing (`store/listing.md`) and `extra.json`.
`store-page.mjs` puts it, and the pictures in `screenshots/`, into the App Store page's draft. It
runs when a commit whose message contains `[store page]` is pushed to the `testflight` branch.
It never submits.

The pictures come from `testStorePictures`, in the `iOS` workflow's artifacts; `pictures.py` turns
them into `screenshots/`. The answers for App Store Connect's forms are in `ANSWERS.md`.

Before submitting, the privacy and support pages must cover iPhone and iPad, not only Android.
