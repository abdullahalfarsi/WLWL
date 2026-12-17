// WLWL — يخلي الموقع ينثبت كتطبيق. يجيب دائماً أحدث نسخة من الشبكة، ويرجع للنسخة المحفوظة إذا ما فيه نت.
const C='wlwl-v1';
self.addEventListener('install',e=>{self.skipWaiting();e.waitUntil(caches.open(C).then(c=>c.addAll(['./','index.html','manifest.json','icons/icon-192.png','icons/icon-512.png']).catch(()=>{})))});
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET'||new URL(r.url).origin!==location.origin||r.url.includes('/api/')||/\.mp4$/.test(r.url))return;
 e.respondWith(fetch(r).then(res=>{if(res.ok&&(r.mode==='navigate'||/\.(html|json|png|js)$/.test(r.url))){const cp=res.clone();caches.open(C).then(c=>c.put(r,cp))}return res}).catch(()=>caches.match(r).then(m=>m||caches.match('index.html'))))});
