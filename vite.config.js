import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// Gera o sw.js com a lista dos arquivos desta versão, para o aplicativo abrir sem internet depois da primeira visita.
// Navegação: tenta a rede e cai para a cópia guardada. Arquivos com nome de versão: cópia guardada primeiro.
function aplicativoOffline() {
  return {
    name: 'ear-aplicativo-offline', apply: 'build',
    generateBundle(_, pacote) {
      const arquivos = Object.keys(pacote).filter((f) => /\.(js|css|woff2)$/.test(f) && !/vietnamese|latin-ext|cyrillic|greek/.test(f)).map((f) => '/' + f)
      const versao = arquivos.find((f) => /assets\/index-.*\.js$/.test(f)) || String(arquivos.length)
      const fonte = `const CACHE = 'ear-${versao.replace(/[^\w-]/g, '')}'
const ARQUIVOS = ${JSON.stringify(['/', '/manifest.webmanifest', '/icone-192.png', '/icone-512.png', ...arquivos])}
self.addEventListener('install', (e) => { e.waitUntil(caches.open(CACHE).then((c) => Promise.all(ARQUIVOS.map((u) => c.add(new Request(u, { cache: 'reload' })).catch(() => null)))).then(() => self.skipWaiting())) })
self.addEventListener('activate', (e) => { e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k.startsWith('ear-') && k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim())) })
self.addEventListener('fetch', (e) => {
  const r = e.request; const u = new URL(r.url)
  if (r.method !== 'GET' || u.origin !== self.location.origin) return
  if (r.mode === 'navigate') {
    e.respondWith(fetch(r).then((resp) => { if (resp.ok) { const copia = resp.clone(); caches.open(CACHE).then((c) => c.put('/', copia)) } return resp }).catch(() => caches.match('/', { cacheName: CACHE, ignoreVary: true }).then((x) => x || Response.error())))
    return
  }
  e.respondWith(caches.match(r, { cacheName: CACHE, ignoreVary: true }).then((x) => x || fetch(r).then((resp) => { if (resp.ok && u.pathname.startsWith('/assets/')) { const copia = resp.clone(); caches.open(CACHE).then((c) => c.put(r, copia)) } return resp })))
})
`
      this.emitFile({ type: 'asset', fileName: 'sw.js', source: fonte })
    },
  }
}

export default defineConfig({ plugins: [react(), aplicativoOffline()] })
