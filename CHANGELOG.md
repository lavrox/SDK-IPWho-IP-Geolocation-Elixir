# Changelog

## [1.0.0] - Unreleased

- First release: `IPWho.lookup/2`, `IPWho.me/1` and `IPWho.bulk/2` (with `!` versions) for [api.ipwho.org](https://api.ipwho.org).
- Result structs for location, time zone, flag, currency and network; `nil` where the API sends `null`.
- The API key is sent in the `X-API-Key` header and hidden from `inspect/1`.
