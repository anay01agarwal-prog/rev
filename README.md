# Rev

Rev it. Study smarter, not harder.

A focus timer set in a 3D city for grades 9 to 12. Get to a spot, choose to study alone, with friends or in public, and set your own study and break times.

## Layout

- `public/index.html`: the whole app. No build step.
- `db/`: database schema for accounts and study rooms (Supabase). `003` has not been applied yet. The publishable key in the page is meant to be public; row level security protects the data.
- `wrangler.jsonc`: tells Cloudflare to serve `public/`.

## Run it locally

    npx serve public
