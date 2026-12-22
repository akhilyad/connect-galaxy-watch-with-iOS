# Onyx online log

A free Supabase project named `onyx` (Paris region). It records how the link behaves, so someone else can see why a watch misbehaves. The iPhone app works without it.

- `migrations/` holds the schema, already applied to the project.
- Tables are in the `onyx` schema, which the web API does not expose. The only ways in are `onyx_ingest` (add records) and `onyx_erase` (delete a device's records).
- Each phone makes a random id and secret. Supabase's security check warns that these two functions can be called without signing in. That is intended: both check the secret, and neither returns any records.
- Limits: 10 devices, 500 records a call, 10,000 records a day per device. Rows are deleted after 30 days, every night.
- Never stored: message text, names, phone numbers, health readings. Kinds and outcomes are checked against fixed patterns.

To look at it, open the Supabase SQL editor and run `select * from onyx.daily order by day desc;` or browse `onyx.errors` and `onyx.link_sessions`.
