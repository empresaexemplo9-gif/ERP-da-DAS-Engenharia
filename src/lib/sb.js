import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_KEY
const devJwt = import.meta.env.VITE_DEV_JWT // só em teste local, nunca em produção

export const configurado = Boolean(url && key)
export const modoTeste = Boolean(devJwt)
// em teste local, a conta é a do token: com mais de uma conta de acesso total, o setor sozinho não diz quem está usando
export const idTeste = (() => { try { return JSON.parse(atob(devJwt.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).sub || null } catch { return null } })()

// Enquanto a pessoa não tem obra (nenhuma cadastrada, ou nenhuma liberada para ela), as telas de obra abrem com uma obra
// em branco, de identificador fixo, para mostrarem as abas e as ferramentas. Nada é gravado nessa obra: a guarda abaixo
// recusa, antes de sair do navegador, todo pedido de gravação que a cite, e troca por uma frase clara o erro de uma
// consulta que dependa dela. Pedido que não cita a obra (cadastro da empresa, banco, frota sem obra) segue normalmente.
export const OBRA_VAZIA = '00000000-0000-0000-0000-000000000000'
let semObra = null // { msg, arquivos }: frase a mostrar e se o envio de arquivos também fica recusado; null quando há obra
export const definirSemObra = (msg, arquivos = true) => { semObra = msg ? { msg, arquivos } : null }
let leituras = null // funções do banco que só consultam; as demais podem gravar e não são chamadas com a obra em branco
const recusa = () => new Response(JSON.stringify({ code: 'EAR-SEM-OBRA', message: semObra?.msg || 'Sem obra.', error: 'sem_obra', statusCode: '400', details: null, hint: null }), { status: 400, headers: { 'Content-Type': 'application/json' } })
async function comGuarda(input, init = {}) {
  if (!semObra) return fetch(input, init)
  const u = typeof input === 'string' ? input : input?.url || String(input); const metodo = (init.method || 'GET').toUpperCase()
  if (metodo === 'GET' || metodo === 'HEAD' || u.includes('/auth/v1/')) return fetch(input, init)
  const cita = u.includes(OBRA_VAZIA) || (typeof init.body === 'string' && init.body.includes(OBRA_VAZIA))
  if (u.includes('/storage/v1/')) return cita || (semObra.arquivos && /\/object\/(?!sign|list|info)/.test(u) && !u.includes('/object/public/')) ? recusa() : fetch(input, init)
  if (!cita) return fetch(input, init)
  const rpc = (u.match(/\/rest\/v1\/rpc\/([A-Za-z0-9_]+)/) || [])[1]
  if (!rpc) return recusa()
  leituras = leituras || fetch(u.replace(/\/rpc\/.*$/, '/rpc/funcoes_de_leitura'), { method: 'POST', headers: init.headers, body: '{}' })
    .then((r) => (r.ok ? r.json() : [])).then((l) => new Set(Array.isArray(l) ? l : [])).catch(() => new Set())
  const l = await leituras; if (!l.size) leituras = null
  if (!l.has(rpc)) return recusa()
  const r = await fetch(input, init)
  return r.ok || !semObra ? r : recusa()
}

export const sb = configurado
  ? createClient(url, key, { global: { fetch: comGuarda }, ...(devJwt ? { accessToken: async () => devJwt } : {}) })
  : null

// lança erro legível em português
export async function q(promise) {
  const { data, error } = await promise
  if (error) throw new Error(traduzir(error))
  return data
}

// listas completas: o servidor devolve no máximo 1.000 linhas por consulta (tabela, view ou rpc que devolve linhas), então busca página a página até esgotar.
// `monta` devolve a consulta ainda sem await; ela precisa de ordem estável (.order por coluna ou conjunto de colunas que não repete) para não pular nem repetir linha
export const todos = async (monta, n = 1000) => { const out = []; for (let i = 0; ; i += n) { const r = await q(monta().range(i, i + n - 1)); out.push(...r); if (r.length < n) return out } }

// erros do banco que chegam em inglês (integridade e permissão) viram frases que o usuário entende;
// as mensagens das regras do sistema já vêm em português e passam como estão
export function traduzir(error) {
  const m = error?.message || String(error); const tab = (re) => (m.match(re) || [])[1]
  switch (error?.code) {
    case '23503': return /is still referenced|on table/.test(m) && !/is not present/.test(error.details || '')
      ? `Não é possível excluir ou alterar este registro: ele está em uso${tab(/on table "([^"]+)"\s*$/) ? ' em “' + tab(/on table "([^"]+)"\s*$/) + '”' : ''}. Retire o vínculo antes, ou marque como inativo.`
      : 'O registro relacionado não existe mais. Atualize a tela e escolha de novo.'
    case '23505': return 'Já existe um registro com estes dados (um campo que não pode repetir está repetido).'
    case '23502': return `Preencha o campo obrigatório${tab(/column "([^"]+)"/) ? ' “' + tab(/column "([^"]+)"/) + '”' : ''}.`
    case '23514': return `Valor fora do permitido${tab(/constraint "([^"]+)"/) ? ' (regra ' + tab(/constraint "([^"]+)"/) + ')' : ''}. Confira os campos.`
    case '22P02': return 'Valor em formato inválido. Confira números e datas.'
    case '42501': return 'O seu perfil não tem permissão para esta operação.'
    case '25006': return 'O seu acesso é somente de consulta: você vê as informações, mas não lança nem altera. Para mudar o nível, fale com a presidência ou a diretoria.'
    default: return m
  }
}
