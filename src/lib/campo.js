// Lançamentos de campo sem internet. O que é digitado fica guardado neste aparelho (IndexedDB do navegador) e é enviado
// quando a conexão volta. Cada lançamento nasce com identificador próprio, então reenviar o mesmo não duplica.
// "pacote" = os cadastros que os formulários de campo precisam, copiados enquanto havia internet.
import { sb, q, modoTeste } from './sb'

const BANCO = 'ear-campo'
let _db
const abrir = () => _db || (_db = new Promise((ok, falha) => {
  if (typeof indexedDB === 'undefined') return falha(new Error('Este navegador não guarda dados para uso sem internet.'))
  const r = indexedDB.open(BANCO, 1)
  r.onupgradeneeded = () => { const d = r.result
    if (!d.objectStoreNames.contains('fila')) d.createObjectStore('fila', { keyPath: 'id' })
    if (!d.objectStoreNames.contains('pacote')) d.createObjectStore('pacote', { keyPath: 'user_id' }) }
  r.onsuccess = () => ok(r.result); r.onerror = () => { _db = null; falha(r.error) }
}))
const tx = async (loja, modo, fn) => { const d = await abrir()
  return new Promise((ok, falha) => { const t = d.transaction(loja, modo); const r = fn(t.objectStore(loja)); t.oncomplete = () => ok(r?.result); t.onerror = t.onabort = () => falha(t.error) }) }

export const novoId = () => (crypto.randomUUID ? crypto.randomUUID() : '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, (c) => (c ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (c / 4)))).toString(16)))
export const semRede = (e) => !navigator.onLine || /Failed to fetch|NetworkError|Load failed|fetch failed|network request failed/i.test(e?.message || String(e || ''))

// nome do aparelho que aparece no registro do envio (pode ser trocado na tela de campo)
export const aparelho = () => localStorage.getItem('ear-aparelho') || (() => { const u = navigator.userAgent
  return `${/Android/i.test(u) ? 'Celular Android' : /iPhone/i.test(u) ? 'iPhone' : /iPad/i.test(u) ? 'iPad' : /Windows/i.test(u) ? 'Computador Windows' : /Mac/i.test(u) ? 'Mac' : 'Aparelho'} · ${/Edg\//.test(u) ? 'Edge' : /Chrome\//.test(u) ? 'Chrome' : /Firefox\//.test(u) ? 'Firefox' : /Safari\//.test(u) ? 'Safari' : 'navegador'}` })()
export const nomearAparelho = (n) => (n?.trim() ? localStorage.setItem('ear-aparelho', n.trim().slice(0, 80)) : localStorage.removeItem('ear-aparelho'))

// sessão guardada pelo login anterior: sem internet, é ela que diz quem está usando o aparelho
export function usuarioGuardado() {
  try { for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i)
    if (/^sb-.*-auth-token$/.test(k)) { const s = JSON.parse(localStorage.getItem(k)); if (s?.user?.id) return s.user } } } catch { /* sem sessão guardada */ }
  return null
}

// ---------- pacote de cadastros ----------
export const lerPacote = (userId) => tx('pacote', 'readonly', (s) => s.get(userId)).catch(() => null)
export const apagarPacote = (userId) => tx('pacote', 'readwrite', (s) => s.delete(userId)).catch(() => null)
const PODE = { ficha: ['diretor', 'engenheiro', 'controller', 'apontador'], requisicao: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'], abastecimento: ['diretor', 'engenheiro', 'adm_equip'] }
export const podeCampo = (perfil, tipo) => (PODE[tipo] || []).includes(perfil)
export const temCampo = (perfil) => Object.keys(PODE).some((t) => podeCampo(perfil, t))
const lista = (p) => p.then((r) => r.data || [], () => [])

// copia para o aparelho o que os formulários de campo usam, obra a obra. Falha de uma lista não derruba as outras.
export async function montarPacote(app) {
  // "hoje" é o dia de quem digita (o ISO direto é UTC e viraria o dia às 21h de Brasília)
  const p = app.eu.perfil; const agora = new Date(); const hoje = new Date(agora.getTime() - agora.getTimezoneOffset() * 60000).toISOString().slice(0, 10); const ano = Number(hoje.slice(0, 4)); const porObra = {}
  const comuns = {}
  if (podeCampo(p, 'ficha') && p !== 'apontador') {
    [comuns.insumos, comuns.veiculos, comuns.materiais] = await Promise.all([lista(sb.from('insumos').select('id, codigo, descricao, unidade, unidade_consumo').order('codigo')),
      lista(sb.from('veiculos_terceiros').select('id, placa, prefixo, cubagem_m3, fornecedores(razao)').eq('ativo', true).order('placa')), lista(sb.from('servico_materiais').select('servico, insumo_id'))])
  }
  if (podeCampo(p, 'requisicao')) comuns.forn = await lista(sb.from('fornecedores').select('id, razao, cnpj').order('razao'))
  if (podeCampo(p, 'abastecimento')) comuns.combs = await lista(sb.from('insumos').select('id, descricao').eq('combustivel', true).order('descricao'))
  for (const o of (app.obras || []).slice(0, 8)) {
    const x = {}
    if (p === 'apontador') {
      const c = app.campo || {}
      x.ficha = { insumos: c.insumos || [], depositos: (c.depositos || []).filter((d) => d.obra_id === o.id), veiculos: c.veiculos || [], equipamentos: (c.equipamentos || []).filter((e) => e.obra_id === o.id), materiais: c.materiais || [],
        parametros: (await sb.rpc('campo_parametros', { p_obra: o.id, p_data: hoje }).then((r) => r.data, () => null)) || {} }
    } else if (podeCampo(p, 'ficha')) {
      const [depositos, equipamentos, plano, dens] = await Promise.all([lista(sb.from('depositos').select('id, nome, tipo, estaca, afastamento_m, densidade, ativo').eq('obra_id', o.id).order('nome')),
        lista(sb.from('equipamentos').select('id, codigo, descricao').eq('obra_id', o.id).eq('ativo', true).order('codigo')),
        lista(sb.from('planejamentos').select('parametros').eq('obra_id', o.id).eq('ano', ano).eq('status', 'aprovado').order('versao', { ascending: false }).limit(1)),
        sb.rpc('parametro_vigente', { p_obra: o.id, p_chave: 'densidade_cbuq', p_data: hoje }).then((r) => r.data, () => null)])
      x.ficha = { insumos: comuns.insumos, depositos, veiculos: comuns.veiculos, equipamentos, materiais: comuns.materiais, parametros: { ...(plano[0]?.parametros || {}), ...(dens != null ? { densidade_cbuq: Number(dens) } : {}) } }
    }
    if (podeCampo(p, 'requisicao')) { const op = await sb.rpc('req_opcoes', { p_obra: o.id }).then((r) => r.data, () => null)
      x.requisicao = { forn: comuns.forn, eqs: op?.equipamentos || [], contratos: op?.contratos || [] } }
    if (podeCampo(p, 'abastecimento')) {
      const [eqs, deps, ops] = await Promise.all([lista(sb.from('equipamentos').select('id, codigo, placa, descricao, medidor, consumo_padrao, servico, operador_id, tanque_l, ativo').or(`obra_id.eq.${o.id},obra_id.is.null`).order('codigo')),
        lista(sb.from('depositos').select('id, nome, insumo_id').eq('obra_id', o.id).eq('ativo', true).not('insumo_id', 'is', null).order('nome')), lista(sb.rpc('operadores_lista', { p_obra: o.id }))])
      x.abastecimento = { eqs, deps, ops, combs: comuns.combs } }
    porObra[o.id] = x
  }
  const pacote = { user_id: app.eu.user_id, em: new Date().toISOString(), eu: app.eu, obras: app.obras, servicos: app.servicos, ccs: app.ccs, regras: app.regras, campo: app.campo, desligadas: app.desligadas || [], porObra }
  await tx('pacote', 'readwrite', (s) => s.put(pacote))
  window.dispatchEvent(new Event('ear-pacote'))
  return pacote
}

// ---------- fila de lançamentos ----------
const avisarFila = () => window.dispatchEvent(new Event('ear-fila'))
export const aoMudarFila = (fn) => { window.addEventListener('ear-fila', fn); return () => window.removeEventListener('ear-fila', fn) }
export async function lerFila(userId) { const d = await tx('fila', 'readonly', (s) => s.getAll()).catch(() => [])
  return (d || []).filter((x) => !userId || x.user_id === userId).sort((a, b) => (a.digitado_em < b.digitado_em ? -1 : 1)) }
export const lerItem = (id) => tx('fila', 'readonly', (s) => s.get(id))
export async function guardarItem(item) { await tx('fila', 'readwrite', (s) => s.put(item)); avisarFila(); return item }
export async function removerItem(id) { await tx('fila', 'readwrite', (s) => s.delete(id)); avisarFila() }
export const pendentes = async (userId) => (await lerFila(userId)).filter((x) => x.situacao !== 'enviado')

// cria ou regrava um lançamento na fila. `dados` é a linha do banco; fichas levam também `linhas`; `fotos` são arquivos escolhidos no aparelho
export async function enfileirar({ id, tipo, obra, user_id, titulo, dados, linhas, fotos, extra }) {
  const antigo = id ? await lerItem(id).catch(() => null) : null
  if (antigo?.situacao === 'enviado') throw new Error('Este lançamento já foi enviado. Altere na tela do sistema.')
  const item = { ...(antigo || {}), id: id || novoId(), tipo, obra_id: obra.id, obra_codigo: obra.codigo, user_id, titulo, dados, linhas: linhas || null, extra: extra || antigo?.extra || null,
    fotos: fotos ? fotos.map((f) => (f.blob ? f : { nome: f.name, tipo: f.type, blob: f, caminho: null })) : antigo?.fotos || [],
    digitado_em: antigo?.digitado_em || new Date().toISOString(), alterado_em: new Date().toISOString(), situacao: 'pendente', erro: null, tentativas: antigo?.tentativas || 0, aparelho: aparelho() }
  return guardarItem(item)
}

const limpaNome = (n) => String(n || 'foto.jpg').replace(/[^\w.\-]/g, '_').slice(-60)
async function subirFoto(caminho, f) {
  const { error } = await sb.storage.from('anexos').upload(caminho, f.blob, { contentType: f.tipo || undefined })
  if (error && !/exists|duplicate/i.test(error.message)) throw new Error(error.message)
}

// envia um lançamento. Cada passo pode ser repetido sem duplicar: registro com o mesmo id é ignorado, foto no mesmo caminho também
async function enviarItem(it) {
  const id = it.id; const marca = Date.parse(it.digitado_em)
  if (it.tipo === 'ficha') {
    await q(sb.from('fichas').upsert({ ...it.dados, id, obra_id: it.obra_id }, { onConflict: 'id', ignoreDuplicates: true }))
    const linhas = (it.linhas || []).filter((l) => Object.values(l).some((v) => v !== '' && v != null))
    if (linhas.length) { const { count, error } = await sb.from('ficha_linhas').select('id', { count: 'exact', head: true }).eq('ficha_id', id); if (error) throw new Error(error.message)
      if (!count) await q(sb.from('ficha_linhas').insert(linhas.map((d, i) => ({ ficha_id: id, ordem: i + 1, dados: d })))) }
    for (const f of it.fotos || []) { if (f.caminho) continue
      const caminho = `${it.obra_id}/fichas/${id}/${marca}-${limpaNome(f.nome)}`; await subirFoto(caminho, f); await q(sb.rpc('ficha_anexar', { p_id: id, p_path: caminho })); f.caminho = caminho }
  } else if (it.tipo === 'requisicao') {
    await q(sb.from('requisicoes').upsert({ ...it.dados, id, obra_id: it.obra_id }, { onConflict: 'id', ignoreDuplicates: true }))
  } else if (it.tipo === 'abastecimento') {
    await q(sb.from('equip_apontamentos').upsert({ ...it.dados, id, obra_id: it.obra_id, horas_trab: 0, horas_paradas: 0 }, { onConflict: 'id', ignoreDuplicates: true }))
    for (const [i, f] of (it.fotos || []).entries()) { if (f.caminho) continue
      const caminho = `${it.obra_id}/abastecimento/${id}/${marca}-${i}-${limpaNome(f.nome)}`; await subirFoto(caminho, f)
      const ja = await sb.from('anexos_doc').select('id', { count: 'exact', head: true }).eq('path', caminho)
      if (!ja.count) await q(sb.from('anexos_doc').insert({ obra_id: it.obra_id, tipo: 'abastecimento', ref_id: id, descricao: 'Foto do abastecimento', path: caminho })); f.caminho = caminho }
  } else throw new Error('Tipo de lançamento desconhecido.')
  await q(sb.rpc('sinc_registrar', { p_id: id, p_tipo: it.tipo, p_digitado: it.digitado_em, p_aparelho: it.aparelho || aparelho() }))
}

let enviando = null
// envia o que está pendente, na ordem em que foi digitado. Sem rede, para e tenta depois; erro de um lançamento não trava os outros
export function sincronizar(userId, { comErros = true } = {}) {
  if (enviando) return enviando
  enviando = (async () => { const r = { enviados: 0, falhas: 0, semRede: false }
    try {
      if (!navigator.onLine) { r.semRede = true; return r }
      if (!modoTeste) { const { data } = await sb.auth.getSession(); if (!data?.session) { r.semSessao = true; return r } }
      // quem tem verificação em duas etapas só envia depois de confirmar o código: antes disso o banco recusaria tudo, com um motivo que não ajuda
      if (!modoTeste) { const n = await sb.auth.mfa.getAuthenticatorAssuranceLevel().then((x) => x.data, () => null); if (n && n.nextLevel === 'aal2' && n.currentLevel !== 'aal2') { r.semSessao = true; return r } }
      for (const it of await pendentes(userId)) {
        if (it.situacao === 'erro' && !comErros) continue
        try { await enviarItem(it)
          await guardarItem({ ...it, situacao: 'enviado', erro: null, enviado_em: new Date().toISOString(), fotos: (it.fotos || []).map((f) => ({ nome: f.nome, caminho: f.caminho })) }); r.enviados++
        } catch (e) {
          if (semRede(e)) { r.semRede = true; await guardarItem({ ...it }).catch(() => null); break }
          await guardarItem({ ...it, situacao: 'erro', erro: e.message, tentativas: (it.tentativas || 0) + 1 }); r.falhas++ }
      }
      // o que já foi enviado sai do aparelho depois de 14 dias
      const corte = Date.now() - 14 * 864e5
      for (const it of await lerFila(userId)) if (it.situacao === 'enviado' && Date.parse(it.enviado_em) < corte) await removerItem(it.id)
    } finally { enviando = null; avisarFila() }
    return r })()
  return enviando
}
