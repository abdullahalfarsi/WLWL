// يصدر تصريح دخول لغرفة الصوت/الفيديو في LiveKit لمستخدم مسجّل في Supabase
const crypto = require('crypto');
const b64u = (b) => Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');

module.exports = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const LIVEKIT_URL = String(process.env.LIVEKIT_URL || 'wss://wlwl-8jq8pxv0.livekit.cloud').trim();
  const LIVEKIT_API_KEY = String(process.env.LIVEKIT_API_KEY || 'APIMpJhNtD9noKJ').trim();
  const LIVEKIT_API_SECRET = String(process.env.LIVEKIT_API_SECRET || '').trim(); // يتحط في Vercel ← Environment Variables
  const SB_URL = process.env.SUPABASE_URL || 'https://wymffqvmveoxgiyzwexf.supabase.co';
  const SB_KEY = process.env.SUPABASE_ANON_KEY || 'sb_publishable_bAE-qIildQZREA-LTaVnhw_K3QCvGP_';
  if (!LIVEKIT_URL || !LIVEKIT_API_KEY || !LIVEKIT_API_SECRET) return res.status(501).json({ error: 'not_configured' });
  const sign = (payload) => {
    const h = b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
    const p = b64u(JSON.stringify(payload));
    const sig = crypto.createHmac('sha256', LIVEKIT_API_SECRET).update(h + '.' + p).digest('base64')
      .replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
    return h + '.' + p + '.' + sig;
  };
  // فحص الإعدادات بدون كشف السر: GET /api/lk-token?check=1
  if (req.method === 'GET' && req.query && req.query.check) {
    const now = Math.floor(Date.now() / 1000);
    const out = {};
    for (const k of [LIVEKIT_API_KEY, 'APIHX6dNf55jSNX', 'API7XVWi4aCugcH']) {
      try {
        const tk = sign({ iss: k, sub: 'check', nbf: now - 10, exp: now + 60, video: { roomList: true } });
        const rr = await fetch(LIVEKIT_URL.replace(/^wss:/, 'https:') + '/twirp/livekit.RoomService/ListRooms', { method: 'POST', headers: { Authorization: 'Bearer ' + tk, 'content-type': 'application/json' }, body: '{}' });
        out[k] = rr.status;
      } catch (e) { out[k] = 'err'; }
    }
    const t = sign({ iss: LIVEKIT_API_KEY, sub: 'check', nbf: now - 10, exp: now + 60, video: { roomList: true } });
    try {
      const r = await fetch(LIVEKIT_URL.replace(/^wss:/, 'https:') + '/twirp/livekit.RoomService/ListRooms', { method: 'POST', headers: { Authorization: 'Bearer ' + t, 'content-type': 'application/json' }, body: '{}' });
      const msg = (await r.text()).slice(0, 160);
      return res.status(200).json({ livekit: r.status, ok: r.ok, msg, keys: out, key: LIVEKIT_API_KEY, secretLength: LIVEKIT_API_SECRET.length, secretPlain: /^[A-Za-z0-9]+$/.test(LIVEKIT_API_SECRET), secretHasQuotesOrSpaces: /["'\s=]/.test(LIVEKIT_API_SECRET) });
    } catch (e) { return res.status(200).json({ ok: false, error: String(e.message || e) }); }
  }
  if (req.method !== 'POST') return res.status(405).json({ error: 'method' });

  const auth = String(req.headers.authorization || '');
  if (!auth.startsWith('Bearer ')) return res.status(401).json({ error: 'auth' });
  let user;
  try {
    const r = await fetch(SB_URL + '/auth/v1/user', { headers: { apikey: SB_KEY, Authorization: auth } });
    if (!r.ok) return res.status(401).json({ error: 'auth' });
    user = await r.json();
  } catch (e) { return res.status(502).json({ error: 'supabase' }); }
  if (!user || !user.id) return res.status(401).json({ error: 'auth' });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const room = String((body && body.room) || '');
  if (!/^live-[0-9a-f-]{36}$/.test(room)) return res.status(400).json({ error: 'room' });

  const now = Math.floor(Date.now() / 1000);
  const payload = {
    iss: LIVEKIT_API_KEY, sub: user.id, nbf: now - 10, exp: now + 6 * 3600,
    name: String((body && body.name) || '').slice(0, 40),
    video: { room, roomJoin: true, canPublish: true, canSubscribe: true, canPublishData: true }
  };
  return res.status(200).json({ url: LIVEKIT_URL, token: sign(payload) });
};
