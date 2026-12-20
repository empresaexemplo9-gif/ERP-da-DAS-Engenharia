// Backup no computador do diretor: o navegador lê os dados e os anexos do sistema e grava numa pasta escolhida por ele.
// A pasta fica vinculada a este navegador (guardada no IndexedDB); nas próximas vezes basta um clique, ou nem isso.
// Mesmo formato do backup externo: dados/AAAA-MM-DD/<esquema>.<tabela>.NNNN.ndjson + _manifesto.json, e arquivos/<bucket>/<caminho>.
import { sb, q, todos } from './sb'
import { hojeISO } from './util'
import { zipTexto } from './xlsx'

export const temPasta = () => typeof window !== 'undefined' && 'showDirectoryPicker' in window
const DIAS = 30
const enc = new TextEncoder()

// ---------- vínculo com a pasta (IndexedDB guarda o acesso que o usuário concedeu)
const bd = () => new Promise((ok, erro) => { const r = indexedDB.open('ear-backup', 1); r.onupgradeneeded = () => r.result.createObjectStore('kv'); r.onsuccess = () => ok(r.result); r.onerror = () => erro(r.error) })
const kv = async (modo, fn) => { const d = await bd(); return new Promise((ok, erro) => { const t = d.transaction('kv', modo); const r = fn(t.objectStore('kv')); t.oncomplete = () => ok(r.result); t.onerror = () => erro(t.error) }) }
export const pastaVinculada = () => kv('readonly', (s) => s.get('pasta')).catch(() => null)
export const desvincular = () => kv('readwrite', (s) => s.delete('pasta'))
export async function vincular() { const h = await window.showDirectoryPicker({ id: 'ear-backup', mode: 'readwrite' }); await kv('readwrite', (s) => s.put(h, 'pasta')); return h }
// pedir = true só dentro de um clique do usuário (o navegador exige)
export async function permitida(h, pedir) {
  if (!h) return false
  if ((await h.queryPermission({ mode: 'readwrite' })) === 'granted') return true
  return pedir ? (await h.requestPermission({ mode: 'readwrite' })) === 'granted' : false
}
export const autoLigado = () => localStorage.getItem('ear-backup-auto') !== '0'
export const definirAuto = (v) => localStorage.setItem('ear-backup-auto', v ? '1' : '0')
export const ultimoLocal = () => localStorage.getItem('ear-backup-ultimo')

// ---------- gravação na pasta
const limpo = (s) => String(s).replace(/[<>:"|?*\\\u0000-\u001f]/g, '_').replace(/^\.+$/, '_').replace(/[. ]+$/, '_') || '_'
async function subpasta(raiz, caminho) { let d = raiz; for (const p of caminho) d = await d.getDirectoryHandle(limpo(p), { create: true }); return d }
async function gravar(dir, nome, conteudo) { const f = await dir.getFileHandle(limpo(nome), { create: true }); const w = await f.createWritable(); await w.write(conteudo); await w.close() }
async function lerTexto(dir, nome) { try { return await (await (await dir.getFileHandle(nome)).getFile()).text() } catch { return null } }
const linhasDe = (t) => (t ? t.split('\n').length : 0)

// lê todas as tabelas em trechos; para cada trecho chama aoTrecho(nomeDoArquivo, texto)
async function lerDados(aoTrecho, progresso) {
  const tabelas = await q(sb.rpc('backup_local_tabelas')); const man = []; let linhas = 0, bytes = 0
  for (let i = 0; i < tabelas.length; i++) { const { esquema, tabela } = tabelas[i]; let off = 0, parte = 1, n = 0, b = 0
    progresso(`Dados: ${tabela} (${i + 1} de ${tabelas.length})`)
    for (;;) { const txt = await q(sb.rpc('backup_local_dump', { p_esquema: esquema, p_tabela: tabela, p_offset: off, p_limit: 2000 })); if (!txt) break
      const k = linhasDe(txt); await aoTrecho(`${esquema}.${tabela}.${String(parte).padStart(4, '0')}.ndjson`, txt); parte++; off += k; n += k; b += enc.encode(txt).length; if (k < 2000) break }
    man.push({ tabela: `${esquema}.${tabela}`, linhas: n, arquivos: parte - 1, bytes: b }); linhas += n; bytes += b }
  return { man, linhas, bytes }
}
const manifesto = (dia, d, extra = {}) => JSON.stringify({ sistema: 'EAR', tipo: 'backup no computador', gerado_em: new Date().toISOString(), pasta: `dados/${dia}`, tabelas: d.man, total_linhas: d.linhas, ...extra,
  observacao: 'Os logins vão sem senha (auth.users traz só identificador e e-mail). Como restaurar: docs/backup-e-restauracao.md no repositório do sistema.' }, null, 1)

// cópia completa na pasta vinculada: dados do dia + anexos que ainda não estão lá (ou mudaram)
export async function copiarParaPasta(h, progresso = () => {}) {
  const inicio = new Date().toISOString(); const dia = hojeISO()
  const base = await h.getDirectoryHandle('EAR-backup', { create: true })
  const pastaDia = await subpasta(base, ['dados', dia])
  const d = await lerDados((nome, txt) => gravar(pastaDia, nome, txt), progresso)
  // anexos
  const pastaArq = await subpasta(base, ['arquivos']); let indice = {}; try { indice = JSON.parse((await lerTexto(pastaArq, '_indice.json')) || '{}') } catch { indice = {} }
  const lista = await todos(() => sb.rpc('backup_local_arquivos').order('bucket').order('nome'))
  const falta = lista.filter((a) => indice[`${a.bucket}/${a.nome}`] !== a.versao); let novos = 0, falhas = 0, bytes = d.bytes
  for (let i = 0; i < falta.length; i++) { const a = falta[i]; progresso(`Anexos: ${i + 1} de ${falta.length}`)
    try { const { data, error } = await sb.storage.from(a.bucket).download(a.nome); if (error || !data) throw new Error(error?.message || 'não encontrado')
      const partes = a.nome.split('/'); const dir = await subpasta(pastaArq, [a.bucket, ...partes.slice(0, -1)]); await gravar(dir, partes[partes.length - 1], data)
      indice[`${a.bucket}/${a.nome}`] = a.versao; novos++; bytes += data.size
      if (novos % 25 === 0) await gravar(pastaArq, '_indice.json', JSON.stringify(indice))
    } catch { falhas++ } }
  await gravar(pastaArq, '_indice.json', JSON.stringify(indice))
  await gravar(pastaDia, '_manifesto.json', manifesto(dia, d, { anexos_no_sistema: lista.length, anexos_copiados_agora: novos, anexos_com_falha: falhas }))
  // guarda as cópias diárias dos últimos 30 dias e a do dia 1º de cada mês
  progresso('Limpando cópias antigas'); let apagadas = 0
  try { const dados = await base.getDirectoryHandle('dados'); const velhas = []
    for await (const [nome, e] of dados.entries()) { if (e.kind !== 'directory' || !/^\d{4}-\d{2}-\d{2}$/.test(nome)) continue
      const idade = (Date.now() - new Date(nome + 'T12:00:00').getTime()) / 86400000; if (idade > 400 || (idade > DIAS && !nome.endsWith('-01'))) velhas.push(nome) }
    for (const nome of velhas) { await dados.removeEntry(nome, { recursive: true }); apagadas++ } } catch { /* limpeza não impede o backup */ }
  await q(sb.rpc('backup_local_registrar', { p_tabelas: d.man.length, p_linhas: d.linhas, p_arquivos: novos, p_falhas: falhas, p_bytes: bytes, p_destino: `Computador · pasta ${h.name}/EAR-backup`, p_inicio: inicio }))
  localStorage.setItem('ear-backup-ultimo', new Date().toISOString())
  return { tabelas: d.man.length, linhas: d.linhas, novos, falhas, anexos: lista.length, apagadas, dia }
}

// navegador sem acesso a pastas: um arquivo .zip só com os dados (os anexos ficam no backup externo)
export async function baixarZip(progresso = () => {}) {
  const inicio = new Date().toISOString(); const dia = hojeISO(); const arqs = []
  const d = await lerDados(async (nome, txt) => { arqs.push([`dados/${dia}/${nome}`, txt]) }, progresso)
  arqs.push([`dados/${dia}/_manifesto.json`, manifesto(dia, d, { anexos: 'não incluídos neste arquivo' })])
  const blob = new Blob([zipTexto(arqs)], { type: 'application/zip' }); const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = `EAR-backup-${dia}.zip`; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 5000)
  await q(sb.rpc('backup_local_registrar', { p_tabelas: d.man.length, p_linhas: d.linhas, p_arquivos: 0, p_falhas: 0, p_bytes: d.bytes, p_destino: 'Computador · arquivo .zip (só dados)', p_inicio: inicio }))
  localStorage.setItem('ear-backup-ultimo', new Date().toISOString())
  return { tabelas: d.man.length, linhas: d.linhas, dia }
}

// confere a cópia mais recente da pasta: cada tabela do índice tem os arquivos e o número de linhas registrados
export async function conferirPasta(h) {
  const base = await h.getDirectoryHandle('EAR-backup'); const dados = await base.getDirectoryHandle('dados'); const dias = []
  for await (const [nome, e] of dados.entries()) if (e.kind === 'directory' && /^\d{4}-\d{2}-\d{2}$/.test(nome)) dias.push(nome)
  if (!dias.length) throw new Error('Não há nenhuma cópia nesta pasta.')
  const dia = dias.sort().pop(); const pasta = await dados.getDirectoryHandle(dia); const m = JSON.parse((await lerTexto(pasta, '_manifesto.json')) || 'null')
  if (!m) throw new Error(`A cópia de ${dia} está sem o índice (_manifesto.json): refaça o backup.`)
  const erros = []; let linhas = 0
  for (const t of m.tabelas) { let n = 0
    for (let p = 1; p <= t.arquivos; p++) { const txt = await lerTexto(pasta, `${t.tabela}.${String(p).padStart(4, '0')}.ndjson`); if (txt == null) { erros.push(`${t.tabela}: falta o arquivo ${p}`); continue } n += linhasDe(txt) }
    if (n !== t.linhas) erros.push(`${t.tabela}: ${n} linha(s) na pasta, ${t.linhas} no índice`); linhas += n }
  let anexos = 0, faltam = 0
  try { const pa = await base.getDirectoryHandle('arquivos'); const indice = JSON.parse((await lerTexto(pa, '_indice.json')) || '{}')
    for (const chave of Object.keys(indice)) { anexos++; try { const partes = chave.split('/').map(limpo); let d = pa; for (const p of partes.slice(0, -1)) d = await d.getDirectoryHandle(p); await d.getFileHandle(partes[partes.length - 1]) } catch { faltam++ } } } catch { /* sem anexos */ }
  if (faltam) erros.push(`${faltam} anexo(s) do índice não estão na pasta`)
  return { dia, tabelas: m.tabelas.length, linhas, anexos, erros }
}

// ao abrir o sistema: se a pasta está vinculada, o navegador mantém a permissão e a última cópia tem mais de 20 horas, copia sozinho
let rodandoAuto = false
export async function backupAutomatico(avisar) {
  if (rodandoAuto) return; rodandoAuto = true
  try { if (!temPasta() || !autoLigado()) return; const u = ultimoLocal(); if (u && Date.now() - new Date(u).getTime() < 20 * 3600000) return
    const h = await pastaVinculada(); if (!h || !(await permitida(h, false))) return
    const r = await copiarParaPasta(h); avisar(`Backup no computador concluído: ${r.linhas} linha(s) de ${r.tabelas} tabelas e ${r.novos} anexo(s) novo(s) na pasta ${h.name}.`, 'ok')
  } catch (e) { avisar('O backup automático no computador não terminou: ' + (e?.message || e) + ' Abra “Usuários e acessos › Cópia de segurança”.', 'alerta') } finally { rodandoAuto = false }
}
