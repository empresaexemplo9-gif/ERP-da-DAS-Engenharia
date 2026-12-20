// Porta de entrada do armazenamento de backup do EAR (Vercel Blob privado).
// Só atende quem manda a chave no cabeçalho x-backup-key; a rotina de backup do Supabase é quem chama.
import { put, list, del, get } from '@vercel/blob'
import { generateClientTokenFromReadWriteToken } from '@vercel/blob/client'
import { timingSafeEqual } from 'node:crypto'

const igual = (a, b) => { const x = Buffer.from(String(a || '')), y = Buffer.from(String(b || '')); return x.length === y.length && x.length > 0 && timingSafeEqual(x, y) }
const corpo = async (req) => { const p = []; for await (const c of req) p.push(c); return Buffer.concat(p) }
const caminhoOk = (p) => typeof p === 'string' && p.length > 0 && p.length < 900 && !p.startsWith('/') && !p.includes('..')

export default async function handler(req, res) {
  const json = (st, o) => { res.statusCode = st; res.setHeader('content-type', 'application/json'); res.end(JSON.stringify(o)) }
  try {
    if (!igual(req.headers['x-backup-key'], process.env.BACKUP_KEY)) return json(401, { erro: 'não autorizado' })
    const u = new URL(req.url, 'http://x'); const op = u.searchParams.get('op'); const pathname = u.searchParams.get('pathname')
    if (op === 'ping') return json(200, { ok: true, armazenamento: !!process.env.BLOB_READ_WRITE_TOKEN })
    if (op === 'put') {            // arquivo pequeno (até ~4 MB): passa por aqui
      if (!caminhoOk(pathname)) return json(400, { erro: 'pathname inválido' })
      const b = await corpo(req)
      const r = await put(pathname, b, { access: 'private', addRandomSuffix: false, allowOverwrite: true, contentType: req.headers['content-type'] || 'application/octet-stream' })
      return json(200, { pathname: r.pathname, bytes: b.length })
    }
    if (op === 'token') {          // arquivo grande: quem chama recebe uma permissão de 15 minutos só para este caminho e envia direto
      if (!caminhoOk(pathname)) return json(400, { erro: 'pathname inválido' })
      const token = await generateClientTokenFromReadWriteToken({ token: process.env.BLOB_READ_WRITE_TOKEN, pathname, addRandomSuffix: false, allowOverwrite: true, validUntil: Date.now() + 15 * 60 * 1000 })
      return json(200, { token })
    }
    if (op === 'list') {
      const r = await list({ prefix: u.searchParams.get('prefix') || undefined, cursor: u.searchParams.get('cursor') || undefined, limit: 1000 })
      return json(200, { blobs: r.blobs.map((b) => ({ pathname: b.pathname, size: b.size, uploadedAt: b.uploadedAt })), cursor: r.cursor || null, hasMore: !!r.hasMore })
    }
    if (op === 'del') {
      const { pathnames } = JSON.parse((await corpo(req)).toString('utf8') || '{}')
      if (!Array.isArray(pathnames) || !pathnames.every(caminhoOk)) return json(400, { erro: 'pathnames inválido' })
      if (pathnames.length) await del(pathnames)
      return json(200, { apagados: pathnames.length })
    }
    if (op === 'get') {
      if (!caminhoOk(pathname)) return json(400, { erro: 'pathname inválido' })
      const r = await get(pathname, { access: 'private' })
      if (!r || r.statusCode !== 200) return json(404, { erro: 'não encontrado' })
      res.statusCode = 200; res.setHeader('content-type', r.blob.contentType || 'application/octet-stream')
      const leitor = r.stream.getReader()
      for (;;) { const { done, value } = await leitor.read(); if (done) break; res.write(Buffer.from(value)) }
      return res.end()
    }
    return json(400, { erro: 'operação desconhecida' })
  } catch (e) { return json(500, { erro: String(e?.message || e).slice(0, 400) }) }
}
