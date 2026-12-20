import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_KEY
const devJwt = import.meta.env.VITE_DEV_JWT // só em teste local, nunca em produção

export const configurado = Boolean(url && key)
export const modoTeste = Boolean(devJwt)
export const sb = configurado
  ? createClient(url, key, devJwt ? { accessToken: async () => devJwt } : {})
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
    default: return m
  }
}
