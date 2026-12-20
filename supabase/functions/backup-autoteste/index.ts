// Diagnóstico do backup externo: envia um arquivo grande (5 MB) direto ao armazenamento, confere que chegou e apaga.
// Mesma chave da função "backup" (cabeçalho x-backup-key).
import { createClient } from 'npm:@supabase/supabase-js@2'
import { put } from 'npm:@vercel/blob/client'
const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } })
Deno.serve(async (req) => {
  const j = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { 'content-type': 'application/json' } })
  try {
    const { data: cfg } = await sb.rpc('backup_cfg')
    if (!cfg?.key || req.headers.get('x-backup-key') !== cfg.key) return j({ erro: 'não autorizado' }, 401)
    const h = { 'x-backup-key': cfg.key, ...(cfg.bypass ? { 'x-vercel-protection-bypass': cfg.bypass } : {}) }
    const porta = async (qs: string, init: RequestInit = {}) => { const r = await fetch(`${cfg.url}/api/backup?${qs}`, { ...init, headers: { ...h, ...(init.headers || {}) } }); const t = await r.text(); if (!r.ok) throw new Error(`${qs}: ${r.status} ${t.slice(0, 200)}`); return JSON.parse(t) }
    const pathname = 'teste/grande.bin'; const tam = 5 * 1024 * 1024
    const { token } = await porta(`op=token&pathname=${encodeURIComponent(pathname)}`)
    await put(pathname, new Blob([new Uint8Array(tam).fill(7)]), { access: 'private', token, contentType: 'application/octet-stream' } as never)
    const l = await porta('op=list&prefix=teste/')
    const achou = l.blobs.find((b: { pathname: string }) => b.pathname === pathname)
    await porta('op=del', { method: 'POST', body: JSON.stringify({ pathnames: l.blobs.map((b: { pathname: string }) => b.pathname) }), headers: { 'content-type': 'application/json' } })
    const depois = await porta('op=list&prefix=teste/')
    return j({ ok: !!achou && achou.size === tam && depois.blobs.length === 0, enviado: tam, recebido: achou?.size ?? null, restou: depois.blobs.length })
  } catch (e) { return j({ erro: String((e as Error).message || e) }, 500) }
})
