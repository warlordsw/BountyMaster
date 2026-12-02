# Bounty Master — Free Cloudflare Workers + D1 Global Sync API

Runs **100% free** on Cloudflare's free tier (**100,000 requests/day**, **5M SQLite reads/day**, **no credit card required**, **zero cold-start sleep**).

## 1-Time Deployment (~2 minutes)

```bash
cd server/cloudflare
npm install
npx wrangler login
npx wrangler d1 create bountymaster-db
```

Copy the `database_id` printed by Cloudflare into `wrangler.toml`, then initialize the schema & deploy:

```bash
npm run db:remote
npm run deploy
```

Your global HTTPS API will immediately go live at:
`https://bountymaster-api.<your-subdomain>.workers.dev`

Paste that URL into `DEFAULT_API_URL` in `companion/bountymaster_sync.py` and push a new release tag (`v1.1.0`) — GitHub Actions will automatically build `BountyMaster-Companion.exe` pre-connected to your live server!
