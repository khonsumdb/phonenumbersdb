# Phone number lookup and reviews

- `index.html`: the whole site. The Supabase address and publishable key are near the top of the script.
- `api/keepalive.js` + `vercel.json`: a daily request that helps keep the free Supabase project from pausing.
- `supabase-schema.sql`: the database tables and security rules, already applied.

Pushing to `main` publishes the site through Vercel.
