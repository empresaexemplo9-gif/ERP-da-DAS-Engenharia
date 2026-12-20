// Backup externo do EAR: copia os dados de todas as tabelas e os arquivos dos buckets para o armazenamento privado na Vercel.
// Chamada pelo agendamento diário do banco, pelo botão do diretor ou por ela mesma (para continuar um backup longo).
// Só atende quem manda a chave guardada no cofre do banco (cabeçalho x-backup-key).
import { createClient } from 'npm:@supabase/supabase-js@2'
import { put as enviarDireto } from 'npm:@vercel/blob/client'

const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } })
const LIMITE_MS = 100_000          // tempo de trabalho por chamada; passou disso, a função se chama de novo e continua
const PARTE = 3_000_000            // tamanho máximo de cada pedaço de dados (bytes)
const PEQUENO = 3_500_000          // até aqui o arquivo passa pela porta da Vercel; acima, vai direto com permissão temporária
const DIAS = 30                    // cópias diárias guardadas; a do dia 1º de cada mês fica por 400 dias
const enc = new TextEncoder()

type Cfg = { url: string; key: string; bypass?: string }
const rpc = async (fn: string, args: Record<string, unknown> = {}) => { const { data, error } = await sb.rpc(fn, args); if (error) throw new Error(`${fn}: ${error.message}`); return data }
const cab = (cfg: Cfg, extra: Record<string, string> = {}) => ({ 'x-backup-key': cfg.key, ...(cfg.bypass ? { 'x-vercel-protection-bypass': cfg.bypass } : {}), ...extra })
async function porta(cfg: Cfg, op: string, q: Record<string, string>, init: RequestInit = {}) {
  const r = await fetch(`${cfg.url}/api/backup?${new URLSearchParams({ op, ...q })}`, { ...init, headers: cab(cfg, (init.headers || {}) as Record<string, string>) })
  const t = await r.text(); if (!r.ok) throw new Error(`armazenamento (${op}) respondeu ${r.status}: ${t.slice(0, 200)}`)
  return JSON.parse(t)
}
async function enviar(cfg: Cfg, pathname: string, corpo: Uint8Array | Blob, tipo: string) {
  const tam = corpo instanceof Blob ? corpo.size : corpo.byteLength
  if (tam <= PEQUENO) { await porta(cfg, 'put', { pathname }, { method: 'POST', body: corpo, headers: { 'content-type': tipo } }); return tam }
  const { token } = await porta(cfg, 'token', { pathname })
  await enviarDireto(pathname, corpo instanceof Blob ? corpo : new Blob([corpo]), { access: 'private', token, contentType: tipo, multipart: tam > 20_000_000 } as never)
  return tam
}
const diaBR = () => new Date().toLocaleDateString('en-CA', { timeZone: 'America/Sao_Paulo' })
// corta o texto (uma linha por registro) em pedaços de até PARTE bytes, sem partir uma linha
function pedacos(b: Uint8Array): Uint8Array[] {
  const out: Uint8Array[] = []; let ini = 0
  while (b.byteLength - ini > PARTE) { let fim = b.lastIndexOf(10, ini + PARTE); if (fim <= ini) { fim = b.indexOf(10, ini + PARTE); if (fim < 0) break } out.push(b.subarray(ini, fim)); ini = fim + 1 }
  out.push(b.subarray(ini)); return out
}
const linhasDe = (b: Uint8Array) => { if (!b.byteLength) return 0; let n = 1; for (let i = 0; i < b.byteLength; i++) if (b[i] === 10) n++; return n }

async function rodar(cfg: Cfg, pedido: { exec?: string; tipo?: string; por?: string }) {
  const t0 = Date.now(); const cansou = () => Date.now() - t0 > LIMITE_MS
  let ex: any
  if (pedido.exec) {
    const { data } = await sb.from('backup_execucoes').select('*').eq('id', pedido.exec).maybeSingle()
    if (!data || data.status !== 'rodando') return { ignorado: 'execução não está em andamento' }
    ex = data
  } else {
    await sb.from('backup_execucoes').update({ status: 'erro', fim: new Date().toISOString(), erro: 'Interrompido: passou de 30 minutos sem terminar.' }).eq('status', 'rodando').lt('inicio', new Date(Date.now() - 30 * 60_000).toISOString())
    const { data: andando } = await sb.from('backup_execucoes').select('id').eq('status', 'rodando').limit(1)
    if (andando?.length) return { ignorado: 'já existe um backup em andamento' }
    const { data, error } = await sb.from('backup_execucoes').insert({ tipo: pedido.tipo === 'manual' ? 'manual' : 'diario', pedido_por: pedido.por || null, pasta: `dados/${diaBR()}`,
      cursor: { fase: 'dados', i: 0, off: 0, parte: 1, man: [], t: { linhas: 0, bytes: 0, arqs: 0 }, voltas: 0 } }).select().single()
    if (error) throw new Error(error.message); ex = data
  }
  const c = ex.cursor; const tot = { linhas: Number(ex.linhas), bytes: Number(ex.bytes), arquivos: Number(ex.arquivos), falhas: Number(ex.arquivos_falha), tabelas: Number(ex.tabelas) }
  const gravar = (extra: Record<string, unknown> = {}) => sb.from('backup_execucoes').update({ cursor: c, linhas: tot.linhas, bytes: tot.bytes, arquivos: tot.arquivos, arquivos_falha: tot.falhas, tabelas: tot.tabelas, ...extra }).eq('id', ex.id)
  const continuar = async () => { c.voltas = (c.voltas || 0) + 1; if (c.voltas > 200) throw new Error('Backup longo demais: passou de 200 continuações.'); await gravar(); await rpc('backup_disparar', { p_exec: ex.id, p_tipo: ex.tipo }); return { continua: true, fase: c.fase } }
  try {
    // 1. dados: cada tabela vira um ou mais arquivos de texto, uma linha em JSON por registro
    if (c.fase === 'dados') {
      const tabelas = await rpc('backup_tabelas') as { esquema: string; tabela: string }[]
      for (; c.i < tabelas.length; c.i++, c.off = 0, c.parte = 1, c.t = { linhas: 0, bytes: 0, arqs: 0 }) {
        const { esquema, tabela } = tabelas[c.i]
        for (;;) {
          const txt = await rpc('backup_dump', { p_esquema: esquema, p_tabela: tabela, p_offset: c.off, p_limit: 2000 }) as string
          if (!txt) break
          const bytes = enc.encode(txt); const n = linhasDe(bytes)
          for (const p of pedacos(bytes)) { await enviar(cfg, `${ex.pasta}/${esquema}.${tabela}.${String(c.parte).padStart(4, '0')}.ndjson`, p, 'application/x-ndjson'); c.parte++; c.t.arqs++; c.t.bytes += p.byteLength }
          c.off += n; c.t.linhas += n; tot.linhas += n; tot.bytes += bytes.byteLength
          if (n < 2000) break
          if (cansou()) return await continuar()
        }
        c.man.push({ tabela: `${esquema}.${tabela}`, linhas: c.t.linhas, arquivos: c.t.arqs, bytes: c.t.bytes }); tot.tabelas++
        if (cansou()) { c.i++; c.off = 0; c.parte = 1; c.t = { linhas: 0, bytes: 0, arqs: 0 }; return await continuar() }
      }
      c.fase = 'arquivos'
    }
    // 2. arquivos dos buckets (fotos, notas, documentos): só o que ainda não foi copiado ou mudou
    if (c.fase === 'arquivos') {
      for (;;) {
        const pend = await rpc('backup_pendentes', { p_limit: 20 }) as { bucket: string; nome: string; versao: string; bytes: number }[]
        if (!pend.length) break
        let ok = 0
        for (const a of pend) {
          try {
            const { data, error } = await sb.storage.from(a.bucket).download(a.nome); if (error || !data) throw new Error(error?.message || 'arquivo não encontrado')
            const tam = await enviar(cfg, `arquivos/${a.bucket}/${a.nome}`, data, data.type || 'application/octet-stream')
            await sb.from('backup_arquivos').upsert({ bucket: a.bucket, nome: a.nome, versao: a.versao, bytes: tam, copiado_em: new Date().toISOString(), erro: null, tentativas: 0 })
            ok++; tot.arquivos++; tot.bytes += tam
          } catch (e) {
            const { data: ant } = await sb.from('backup_arquivos').select('tentativas, versao').eq('bucket', a.bucket).eq('nome', a.nome).maybeSingle()
            await sb.from('backup_arquivos').upsert({ bucket: a.bucket, nome: a.nome, versao: a.versao, bytes: a.bytes, erro: String((e as Error).message || e).slice(0, 300), tentativas: (ant && ant.versao === a.versao ? ant.tentativas : 0) + 1 })
            tot.falhas++
          }
          if (cansou()) return await continuar()
        }
        if (!ok) break     // nada andou neste lote: para aqui e tenta de novo no próximo backup
      }
      c.fase = 'fim'
    }
    // 3. índice do dia e limpeza das cópias antigas
    const man = { sistema: 'EAR', gerado_em: new Date().toISOString(), pasta: ex.pasta, tabelas: c.man, total_linhas: tot.linhas, arquivos_copiados_nesta_execucao: tot.arquivos,
      como_restaurar: 'Veja docs/backup-e-restauracao.md no repositório do sistema.' }
    await enviar(cfg, `${ex.pasta}/_manifesto.json`, enc.encode(JSON.stringify(man, null, 1)), 'application/json')
    let apagados = 0
    try {
      const velhos: string[] = []; let cursor = ''
      for (let v = 0; v < 50; v++) {
        const r = await porta(cfg, 'list', cursor ? { prefix: 'dados/', cursor } : { prefix: 'dados/' })
        for (const b of r.blobs) { const dia = String(b.pathname).split('/')[1] || ''; const idade = (Date.now() - new Date(dia + 'T12:00:00Z').getTime()) / 86_400_000
          if (/^\d{4}-\d{2}-\d{2}$/.test(dia) && (idade > 400 || (idade > DIAS && !dia.endsWith('-01')))) velhos.push(b.pathname) }
        if (!r.hasMore || !r.cursor) break; cursor = r.cursor
      }
      for (let i = 0; i < velhos.length; i += 200) { await porta(cfg, 'del', {}, { method: 'POST', body: JSON.stringify({ pathnames: velhos.slice(i, i + 200) }), headers: { 'content-type': 'application/json' } }); apagados += Math.min(200, velhos.length - i) }
    } catch (e) { c.limpeza_erro = String((e as Error).message || e).slice(0, 200) }
    c.fase = 'ok'; c.apagados = apagados; c.man = undefined
    await gravar({ status: 'ok', fim: new Date().toISOString(), erro: tot.falhas ? `${tot.falhas} arquivo(s) não puderam ser copiados; serão tentados de novo no próximo backup.` : null })
    return { ok: true, ...tot, apagados }
  } catch (e) {
    await gravar({ status: 'erro', fim: new Date().toISOString(), erro: String((e as Error).message || e).slice(0, 500) })
    return { erro: String((e as Error).message || e) }
  }
}

Deno.serve(async (req) => {
  try {
    const cfg = await rpc('backup_cfg') as Cfg
    const chave = req.headers.get('x-backup-key') || ''
    if (!cfg?.key || !cfg?.url || chave.length !== cfg.key.length || chave !== cfg.key) return new Response(JSON.stringify({ erro: 'não autorizado' }), { status: 401, headers: { 'content-type': 'application/json' } })
    const pedido = await req.json().catch(() => ({}))
    const tarefa = rodar(cfg, pedido)
    if (pedido.espera) return new Response(JSON.stringify(await tarefa), { headers: { 'content-type': 'application/json' } })
    // @ts-ignore: disponível no ambiente das funções do Supabase
    EdgeRuntime.waitUntil(tarefa)
    return new Response(JSON.stringify({ ok: true, iniciado: true }), { status: 202, headers: { 'content-type': 'application/json' } })
  } catch (e) { return new Response(JSON.stringify({ erro: String((e as Error).message || e) }), { status: 500, headers: { 'content-type': 'application/json' } }) }
})
