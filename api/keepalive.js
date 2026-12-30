// Daily ping so the Supabase project sees real activity.
// Runs from the Vercel cron in vercel.json (once a day).
const URL_ = process.env.SUPABASE_URL || 'https://ydxkjfupygwaxobnwfdf.supabase.co';
const KEY  = process.env.SUPABASE_KEY || 'sb_publishable_zwXrz1_Ipb7gpXhPbSxH2g_rNKTMst-';

module.exports = async (req, res) => {
  const h = { apikey: KEY };
  try {
    const paths = ['number_stats?select=id&limit=1', 'numbers?select=id&limit=1', 'reviews?select=id&limit=1'];
    const out = [];
    for (const p of paths) {
      const r = await fetch(`${URL_}/rest/v1/${p}`, { headers: h });
      out.push(r.status);
    }
    res.status(out.every(s => s === 200) ? 200 : 502).json({ ok: out.every(s => s === 200), statuses: out, at: new Date().toISOString() });
  } catch (e) {
    res.status(500).json({ ok: false, error: String(e) });
  }
};
